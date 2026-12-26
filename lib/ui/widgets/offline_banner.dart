// ui/widgets/offline_banner.dart
//
// Calm Material 3 offline/error banner and user-facing playback error mapper.
// Surfaces clear messages for no internet, LOGIN_REQUIRED (with one-tap Sign
// in), and temporary YouTube unavailability.

import 'package:flutter/material.dart';

class FriendlyPlaybackError {
  final String message;
  final bool needsSignIn;
  final bool isOffline;

  const FriendlyPlaybackError({
    required this.message,
    this.needsSignIn = false,
    this.isOffline = false,
  });

  /// Maps raw error text/reason into a calm, user-friendly message.
  static FriendlyPlaybackError classify(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('login_required') || lower.contains('sign in')) {
      return const FriendlyPlaybackError(
        message: 'YouTube asked you to sign in to play this track.',
        needsSignIn: true,
      );
    }
    if (lower.contains('offline') ||
        lower.contains('no internet') ||
        lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('dns')) {
      return const FriendlyPlaybackError(
        message: 'No internet connection. Play your downloaded songs offline.',
        isOffline: true,
      );
    }
    return const FriendlyPlaybackError(
      message: 'YouTube playback is temporarily unavailable.',
    );
  }
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.icon = Icons.wifi_off_rounded,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurface),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
