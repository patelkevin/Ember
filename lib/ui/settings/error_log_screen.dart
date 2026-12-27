// ui/settings/error_log_screen.dart
//
// Viewer for the local, sanitized error log (no network upload). Lets users
// inspect, share (via share_plus), or clear recorded errors.

import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/error_log_service.dart';
import '../app_theme.dart';
import '../widgets/common_widgets.dart';

class ErrorLogScreen extends StatefulWidget {
  const ErrorLogScreen({super.key});

  @override
  State<ErrorLogScreen> createState() => _ErrorLogScreenState();
}

class _ErrorLogScreenState extends State<ErrorLogScreen> {
  String _log = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final content = await ErrorLogService.instance.readAll();
    if (!mounted) return;
    setState(() {
      _log = content;
      _loading = false;
    });
  }

  Future<void> _share() async {
    if (_log.isEmpty) return;
    final file = await ErrorLogService.instance.getExistingFile();
    if (file != null) {
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'ember error log',
      );
    } else {
      await Share.share(_log, subject: 'ember error log');
    }
  }

  Future<void> _clear() async {
    await ErrorLogService.instance.clear();
    if (!mounted) return;
    setState(() => _log = '');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        elevation: 0,
        leading: const AppBackButton(),
        title: const Text('Error log'),
        actions: [
          IconButton(
            tooltip: 'Share log',
            icon: const Icon(Icons.share_outlined),
            onPressed: _log.isEmpty ? null : _share,
          ),
          IconButton(
            tooltip: 'Clear log',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _log.isEmpty ? null : _clear,
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: EmberLoadingIndicator(size: 48, contained: true))
          : _log.trim().isEmpty
              ? const Center(
                  child: EmptyState(
                    icon: Icons.check_circle_outline_rounded,
                    title: 'No errors recorded',
                    message:
                        'Any crashes or playback errors stay on this device only.',
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.screenMargin),
                  child: SelectableText(
                    _log,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: cs.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
    );
  }
}
