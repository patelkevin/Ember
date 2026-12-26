// ui/update/update_dialog.dart
//
// Material 3 "Update available" dialog, themed to Ember's color scheme.
// Binds to UpdateController for live download progress. Actions: Skip this
// version / Later / Update Now — the last becomes a progress bar + Cancel while
// downloading, and a "grant permission" prompt if the OS blocks the install.

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/update_controller.dart';
import '../../models/github_release.dart';
import '../app_theme.dart';

/// Shows the update dialog for [rel]. Barrier-dismissible; closing resets the
/// controller's transient download state.
void showUpdateDialog(GitHubRelease rel) {
  Get.dialog(_UpdateDialog(release: rel), barrierColor: Colors.black54)
      .whenComplete(() => UpdateController.to.resetPhase());
}

class _UpdateDialog extends StatelessWidget {
  final GitHubRelease release;
  const _UpdateDialog({required this.release});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final c = UpdateController.to;
    return Dialog(
      backgroundColor: cs.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(Icons.system_update_rounded, color: cs.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Update available',
                            style: theme.textTheme.headlineSmall?.copyWith(
                                color: cs.onSurface,
                                fontSize: 20,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('ember ${release.version} is available.',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant, fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _VersionRow(current: c.currentVersion.value, latest: release.version),
              if (release.publishedAt != null) ...[
                const SizedBox(height: 6),
                Text('Released ${_fmtDate(release.publishedAt!)}',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant)),
              ],
              const SizedBox(height: 18),
              Text("What's new",
                  style: theme.textTheme.titleSmall?.copyWith(
                      color: cs.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              _Notes(body: release.body),
              const SizedBox(height: 12),
              // Live progress / errors / actions (the footer wraps its own Obx).
              _Footer(c: c, release: release),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmtDate(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final local = d.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }
}

class _VersionRow extends StatelessWidget {
  final String current;
  final String latest;
  const _VersionRow({required this.current, required this.latest});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        _chip(context, current.isEmpty ? '—' : current, muted: true),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.arrow_forward_rounded,
              size: 16, color: cs.onSurfaceVariant),
        ),
        _chip(context, latest, muted: false),
      ],
    );
  }

  Widget _chip(BuildContext context, String text, {required bool muted}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: muted
            ? cs.surfaceContainerHighest
            : cs.primary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: muted ? cs.outlineVariant : cs.primary),
      ),
      child: Text(text,
          style: theme.textTheme.labelSmall?.copyWith(
              color: muted ? cs.onSurfaceVariant : cs.primary,
              fontWeight: FontWeight.w600)),
    );
  }
}

class _Notes extends StatelessWidget {
  final String body;
  const _Notes({required this.body});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = body.isEmpty ? 'No release notes provided.' : body;
    return Container(
      constraints: const BoxConstraints(maxHeight: 220),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Scrollbar(
        child: SingleChildScrollView(
          child: Text(text,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant, fontSize: 13, height: 1.5)),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final UpdateController c;
  final GitHubRelease release;
  const _Footer({required this.c, required this.release});

  @override
  Widget build(BuildContext context) {
    // Obx here (not around the widget construction) so the reactive reads of
    // phase/progress/errorMessage happen INSIDE the observer's builder.
    return Obx(() => _content(context));
  }

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    switch (c.phase.value) {
      case UpdatePhase.downloading:
        final pct = (c.progress.value * 100).clamp(0, 100).toStringAsFixed(0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Downloading…',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant, fontSize: 13)),
                Text('$pct%',
                    style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.primary, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: c.progress.value == 0 ? null : c.progress.value,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: c.cancelDownload,
                child: const Text('Cancel'),
              ),
            ),
          ],
        );

      case UpdatePhase.needsPermission:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(c.errorMessage.value ?? 'Permission required.',
                style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant, fontSize: 13)),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () => Get.back(), child: const Text('Later')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    await c.openPermissionSettings();
                  },
                  child: const Text('Open settings'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: c.retryInstall,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ],
        );

      case UpdatePhase.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(c.errorMessage.value ?? 'Something went wrong.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.error, fontSize: 13)),
            const SizedBox(height: 8),
            _Actions(c: c, release: release, updateLabel: 'Retry'),
          ],
        );

      case UpdatePhase.done:
      case UpdatePhase.idle:
        return _Actions(c: c, release: release, updateLabel: 'Update Now');
    }
  }
}

class _Actions extends StatelessWidget {
  final UpdateController c;
  final GitHubRelease release;
  final String updateLabel;
  const _Actions({
    required this.c,
    required this.release,
    required this.updateLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      children: [
        TextButton(
          onPressed: () {
            c.ignoreVersion();
            Get.back();
          },
          child: Text('Skip this version',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: cs.onSurfaceVariant)),
        ),
        const Spacer(),
        TextButton(onPressed: () => Get.back(), child: const Text('Later')),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () => c.downloadAndInstall(release),
          child: Text(updateLabel),
        ),
      ],
    );
  }
}
