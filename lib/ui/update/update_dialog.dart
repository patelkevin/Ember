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
      backgroundColor: cs.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.system_update_rounded,
                    color: cs.primary, size: 28),
              ),
              const SizedBox(height: 16),
              Text(
                'Update available',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'A new version of Ember is ready to install.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              // Live progress / errors / actions (the footer wraps its own Obx).
              _Footer(c: c, release: release),
            ],
          ),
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
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                TextButton(
                    onPressed: () => Get.back(), child: const Text('Later')),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.primary,
                    foregroundColor: cs.onPrimary,
                  ),
                  onPressed: () async {
                    await c.openPermissionSettings();
                  },
                  child: const Text('Open settings'),
                ),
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
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: () {
            c.ignoreVersion();
            Get.back();
          },
          child: Text('Skip',
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: cs.onSurfaceVariant)),
        ),
        const Spacer(),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 42),
            shape: const StadiumBorder(),
          ),
          onPressed: () => Get.back(),
          child: const Text('Later'),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 42),
            shape: const StadiumBorder(),
            backgroundColor: cs.primary,
            foregroundColor: cs.onPrimary,
          ),
          onPressed: () => c.downloadAndInstall(release),
          child: Text(updateLabel),
        ),
      ],
    );
  }
}
