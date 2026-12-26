// ui/settings/settings_screen.dart
//
// Settings screen with search filter, small-caps group labels, rounded grouped
// cards with thin dividers, and bottom dock padding.

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:share_plus/share_plus.dart';

import '../../controllers/update_controller.dart';
import '../../services/audio_stream_cache.dart';
import '../../services/backup_service.dart';
import '../../services/update_service.dart';
import '../../services/yt_auth_service.dart';
import '../app_theme.dart';
import '../shell/responsive.dart';
import '../library/local_music_screen.dart';
import '../update/update_dialog.dart';
import '../widgets/mini_player.dart';
import 'error_log_screen.dart';
import 'yt_login_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _version = '';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    UpdateService.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final rel = await UpdateController.to.checkManual();
      if (!mounted) return;
      if (rel != null) {
        showUpdateDialog(rel);
      } else {
        _toast("You're up to date.");
      }
    } on UpdateException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Update check failed.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    Get.snackbar('Updates', msg,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: cs.surfaceContainerHigh,
        colorText: cs.onSurface,
        duration: const Duration(seconds: 2));
  }

  Future<void> _exportBackup() async {
    final cs = Theme.of(context).colorScheme;
    try {
      final file = await BackupService.writeExportFile();
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'ember backup',
      );
    } catch (e) {
      if (!mounted) return;
      Get.snackbar('Export failed', e.toString(),
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: cs.surfaceContainerHigh,
          colorText: cs.onSurface,
          duration: const Duration(seconds: 3));
    }
  }

  Future<void> _showImportBackupDialog() async {
    final cs = Theme.of(context).colorScheme;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: cs.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            const SheetHandle(),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.folder_open_rounded, color: cs.secondary),
              title: const Text('Choose file'),
              subtitle: const Text('Pick ember_backup_v1.json from storage'),
              onTap: () => Navigator.of(ctx).pop('file'),
            ),
            ListTile(
              leading: Icon(Icons.content_paste_rounded, color: cs.secondary),
              title: const Text('Paste JSON'),
              subtitle: const Text('Paste backup contents directly'),
              onTap: () => Navigator.of(ctx).pop('paste'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    String? raw;
    if (choice == 'file') {
      try {
        raw = await BackupService.pickBackupJson();
      } catch (e) {
        if (!mounted) return;
        Get.snackbar('Import failed', 'Could not open file: $e',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: cs.surfaceContainerHigh,
            colorText: cs.onSurface,
            duration: const Duration(seconds: 4));
        return;
      }
    } else {
      final controller = TextEditingController();
      raw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: cs.surfaceContainerHigh,
          title: const Text('Paste backup JSON'),
          content: SizedBox(
            width: double.maxFinite,
            child: TextField(
              controller: controller,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: 'Paste Ember backup JSON here',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text),
              child: const Text('Preview'),
            ),
          ],
        ),
      );
      controller.dispose();
    }

    if (raw == null || raw.trim().isEmpty || !mounted) return;

    final BackupPreview preview;
    try {
      preview = BackupService.previewFromJson(raw);
    } on BackupFormatException catch (e) {
      if (!mounted) return;
      Get.snackbar('Invalid backup', e.message,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: cs.surfaceContainerHigh,
          colorText: cs.onSurface,
          duration: const Duration(seconds: 4));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cs.surfaceContainerHigh,
        title: const Text('Import this backup?'),
        content: Text(preview.confirmationSummary),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      final result = await BackupService.importFromJson(raw);
      if (!mounted) return;
      Get.snackbar('Backup restored', result.summary,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: cs.surfaceContainerHigh,
          colorText: cs.onSurface,
          duration: const Duration(seconds: 4));
    } on BackupFormatException catch (e) {
      if (!mounted) return;
      Get.snackbar('Import failed', e.message,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: cs.surfaceContainerHigh,
          colorText: cs.onSurface,
          duration: const Duration(seconds: 4));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomPad =
        bottomDockInset(context) + MediaQuery.paddingOf(context).bottom;

    final accountItems = <Widget>[
      Obx(() {
        final signedIn = YtAuthService.instance.isSignedIn.value;
        if (!signedIn) {
          return _SettingTile(
            icon: Icons.account_circle_outlined,
            title: 'Profile & sign-in',
            subtitle: 'Sign in to sync library & stats',
            trailing: const _Chevron(),
            onTap: () async {
              final cs = Theme.of(context).colorScheme;
              final ok = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => const YtLoginScreen()),
              );
              if (ok == true && mounted) {
                Get.snackbar('Account', 'Signed in.',
                    snackPosition: SnackPosition.BOTTOM,
                    backgroundColor: cs.surfaceContainerHigh,
                    colorText: cs.onSurface,
                    duration: const Duration(seconds: 2));
              }
            },
          );
        }
        return _SettingTile(
          icon: Icons.account_circle_rounded,
          title: 'Profile & sign-in',
          subtitle: 'Connected account',
          trailing: TextButton(
            style: TextButton.styleFrom(foregroundColor: cs.error),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Sign out?'),
                  content: const Text(
                      'Your local library and playlists will stay on this device.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: cs.error,
                        foregroundColor: cs.onError,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await YtAuthService.instance.signOut();
              }
            },
            child: const Text('Sign out'),
          ),
          onTap: () {},
        );
      }),
    ];

    final playbackItems = <Widget>[
      const _DirectStreamingTile(),
      _SettingTile(
        icon: Icons.folder_outlined,
        title: 'On this device',
        subtitle: 'Browse local songs, albums, and artists',
        trailing: const _Chevron(),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LocalMusicScreen()),
        ),
      ),
    ];

    const storageItems = <Widget>[
      _DataSaverTile(),
      _StreamCacheTile(),
    ];

    final backupItems = <Widget>[
      _SettingTile(
        icon: Icons.upload_file_outlined,
        title: 'Export library',
        subtitle: 'Save playlists, liked songs & history',
        trailing: const _Chevron(),
        onTap: _exportBackup,
      ),
      _SettingTile(
        icon: Icons.download_for_offline_outlined,
        title: 'Import backup',
        subtitle: 'Restore from an Ember backup JSON',
        trailing: const _Chevron(),
        onTap: _showImportBackupDialog,
      ),
    ];

    final aboutItems = <Widget>[
      _SettingTile(
        icon: Icons.info_outline_rounded,
        title: 'About Ember',
        subtitle: _version.isEmpty ? 'Version' : 'Version $_version',
        trailing: _checking
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: cs.secondary),
              )
            : const _Chevron(),
        onTap: _checkForUpdates,
      ),
      _SettingTile(
        icon: Icons.bug_report_outlined,
        title: 'Error log',
        subtitle: 'View, share, or clear local errors',
        trailing: const _Chevron(),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ErrorLogScreen()),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: cs.surface,
      body: ScreenWithMiniPlayer(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.only(bottom: bottomPad),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenMargin, 8, AppSpacing.screenMargin, 8),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Back',
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.72),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.of(context).maybePop(),
                              child: const SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  Icons.arrow_back_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Settings',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
              const _SectionLabel('Account'),
              _Group(children: accountItems),
              const _SectionLabel('Playback & audio'),
              _Group(children: playbackItems),
              const _SectionLabel('Downloads & storage'),
              const _Group(children: storageItems),
              const _SectionLabel('Backup'),
              _Group(children: backupItems),
              const _SectionLabel('About'),
              _Group(children: aboutItems),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin + 4, 24, AppSpacing.screenMargin, 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group({required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenMargin),
      child: Column(
        children: List.generate(children.length, (i) {
          final isFirst = i == 0;
          final isLast = i == children.length - 1;
          final radius = BorderRadius.vertical(
            top: Radius.circular(isFirst ? 20 : 8),
            bottom: Radius.circular(isLast ? 20 : 8),
          );
          return Padding(
            padding: EdgeInsets.only(bottom: isLast ? 0 : 4),
            child: Material(
              color: cs.surfaceContainerLow,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: children[i],
            ),
          );
        }),
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => Icon(
        Icons.chevron_right_rounded,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
}

class _SettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _SettingTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return InkWell(
      onTap: () {
        AppHaptics.light();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: subtitle != null && subtitle!.length > 40
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Icon(icon, color: cs.onSurfaceVariant, size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _StreamCacheTile extends StatefulWidget {
  const _StreamCacheTile();

  @override
  State<_StreamCacheTile> createState() => _StreamCacheTileState();
}

class _StreamCacheTileState extends State<_StreamCacheTile> {
  int _bytes = 0;

  @override
  void initState() {
    super.initState();
    _refreshSize();
  }

  Future<void> _refreshSize() async {
    try {
      final cache = await AudioStreamCache.instance();
      final total = await cache.totalBytes();
      if (mounted) setState(() => _bytes = total);
    } catch (_) {}
  }

  Future<void> _clear() async {
    final cache = await AudioStreamCache.instance();
    await cache.clear();
    if (!mounted) return;
    setState(() => _bytes = 0);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Stream cache cleared')),
    );
  }

  String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    return _SettingTile(
      icon: Icons.cached_rounded,
      title: 'Stream cache',
      subtitle: '${_formatMb(_bytes)} / 512 MB · tap Clear to free space',
      trailing: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.secondary,
        ),
        onPressed: _bytes > 0 ? _clear : null,
        child: const Text('Clear'),
      ),
      onTap: () {
        if (_bytes > 0) _clear();
      },
    );
  }
}

class _DataSaverTile extends StatefulWidget {
  const _DataSaverTile();

  @override
  State<_DataSaverTile> createState() => _DataSaverTileState();
}

class _DataSaverTileState extends State<_DataSaverTile> {
  bool _enabled = Hive.box('AppPrefs').get('dataSaver') == true;

  void _toggle(bool v) {
    setState(() => _enabled = v);
    Hive.box('AppPrefs').put('dataSaver', v);
  }

  @override
  Widget build(BuildContext context) {
    return _SettingTile(
      icon: Icons.data_saver_on_rounded,
      title: 'Data saver',
      subtitle: 'Skip audio preloading on mobile data',
      trailing: Switch(value: _enabled, onChanged: _toggle),
      onTap: () => _toggle(!_enabled),
    );
  }
}

class _DirectStreamingTile extends StatefulWidget {
  const _DirectStreamingTile();

  @override
  State<_DirectStreamingTile> createState() => _DirectStreamingTileState();
}

class _DirectStreamingTileState extends State<_DirectStreamingTile> {
  static const _prefKey = 'directStreamingNoProxy';
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    _enabled = Hive.box('AppPrefs').get(_prefKey, defaultValue: false) == true;
  }

  void _toggle(bool v) {
    setState(() => _enabled = v);
    Hive.box('AppPrefs').put(_prefKey, v);
  }

  @override
  Widget build(BuildContext context) {
    return _SettingTile(
      icon: Icons.bolt_rounded,
      title: 'Direct streaming (no proxy)',
      subtitle: 'Bypass local loopback proxy as an escape hatch',
      trailing: Switch(value: _enabled, onChanged: _toggle),
      onTap: () => _toggle(!_enabled),
    );
  }
}
