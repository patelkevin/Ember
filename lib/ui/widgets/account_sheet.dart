// ui/widgets/account_sheet.dart
//
// Centered Material 3 Expressive Account & Quick Menu modal opened from the
// top-right profile icon on Home and Library. Matches the Ember DESIGN.md
// grouped card geometry with a 12-lobe scalloped avatar badge.

import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../services/update_service.dart';
import '../../services/yt_auth_service.dart';
import '../../services/yt_music_service.dart';
import '../explore/explore_screen.dart';
import '../history/history_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/yt_login_screen.dart';
import '../theme/motion.dart';

/// Shared cached Google account profile across all top-right avatar buttons
/// and the quick menu dialog.
final ValueNotifier<({String name, String photoUrl})?> accountProfileNotifier =
    ValueNotifier<({String name, String photoUrl})?>(null);

bool _fetchingAccountProfile = false;

void refreshAccountProfile({bool force = false}) {
  if (!YtAuthService.instance.isSignedIn.value) {
    accountProfileNotifier.value = null;
    return;
  }
  if (_fetchingAccountProfile) return;
  if (!force && accountProfileNotifier.value != null) return;
  _fetchingAccountProfile = true;
  YtMusicService.fetchAccountProfile().then((p) {
    _fetchingAccountProfile = false;
    if (p != null) {
      accountProfileNotifier.value = p;
    }
  });
}

/// Header icon button placed beside [AccountAvatarButton] opening recent
/// listening history (last 50 songs).
class HeaderHistoryButton extends StatelessWidget {
  const HeaderHistoryButton({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: 'Listening history',
      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
      icon: Icon(
        Icons.history_rounded,
        color: cs.onSurface.withValues(alpha: 0.88),
        size: 25,
      ),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const HistoryScreen()),
      ),
    );
  }
}

/// Top-right header button showing the signed-in Google account's pfp (or an
/// outline person icon when signed out).
class AccountAvatarButton extends StatelessWidget {
  final Color? backgroundColor;
  const AccountAvatarButton({super.key, this.backgroundColor});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Obx(() {
      final signedIn = YtAuthService.instance.isSignedIn.value;
      if (signedIn && accountProfileNotifier.value == null) {
        refreshAccountProfile();
      } else if (!signedIn && accountProfileNotifier.value != null) {
        accountProfileNotifier.value = null;
      }
      return ValueListenableBuilder<({String name, String photoUrl})?>(
        valueListenable: accountProfileNotifier,
        builder: (context, profile, _) {
          final photo = signedIn ? (profile?.photoUrl ?? '') : '';
          return IconButton(
            tooltip: 'Account & menu',
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              backgroundColor: backgroundColor,
            ),
            onPressed: () => showAccountSheet(context),
            icon: photo.isNotEmpty
                ? ClipOval(
                    child: CachedNetworkImage(
                      imageUrl: photo,
                      width: 30,
                      height: 30,
                      fit: BoxFit.cover,
                      memCacheWidth: 120,
                      memCacheHeight: 120,
                      errorWidget: (_, __, ___) => Icon(
                        Icons.account_circle_outlined,
                        color: cs.onSurface,
                        size: 26,
                      ),
                    ),
                  )
                : Icon(
                    Icons.account_circle_outlined,
                    color: cs.onSurface,
                    size: 26,
                  ),
          );
        },
      );
    });
  }
}

Future<void> showAccountSheet(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.68),
    transitionDuration: AppMotion.standard,
    pageBuilder: (ctx, _, __) => const _AccountDialog(),
    transitionBuilder: (_, anim, __, child) {
      final curved =
          CurvedAnimation(parent: anim, curve: AppMotion.emphasizedDecelerate);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog();

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    UpdateService.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
    if (YtAuthService.instance.isSignedIn.value) {
      refreshAccountProfile(force: accountProfileNotifier.value == null);
    } else {
      accountProfileNotifier.value = null;
    }
  }

  void _push(BuildContext context, Widget screen) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      elevation: 0,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Account group ─────────────────────────────────────────────
            Obx(() {
              final signedIn = YtAuthService.instance.isSignedIn.value;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MenuCard(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(20),
                      bottom: Radius.circular(6),
                    ),
                    onTap: signedIn
                        ? () => _push(context, const SettingsScreen())
                        : () => _push(context, const YtLoginScreen()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 18),
                      child: ValueListenableBuilder<
                          ({String name, String photoUrl})?>(
                        valueListenable: accountProfileNotifier,
                        builder: (_, profile, __) {
                          final photo =
                              signedIn ? (profile?.photoUrl ?? '') : '';
                          final name =
                              signedIn ? (profile?.name ?? '') : '';
                          return Row(
                            children: [
                              ClipPath(
                                clipper: const _CookieClipper(lobes: 12),
                                child: SizedBox(
                                  width: 58,
                                  height: 58,
                                  child: photo.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: photo,
                                          fit: BoxFit.cover,
                                          memCacheWidth: 180,
                                          memCacheHeight: 180,
                                          errorWidget: (_, __, ___) =>
                                              _ScallopedAvatar(
                                            color: cs.primary,
                                            iconColor: cs.onPrimary,
                                            icon: Icons.person_rounded,
                                          ),
                                        )
                                      : _ScallopedAvatar(
                                          color: cs.primary,
                                          iconColor: cs.onPrimary,
                                          icon: signedIn
                                              ? Icons.person_rounded
                                              : Icons.account_circle_outlined,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                child: Text(
                                  signedIn
                                      ? (name.isNotEmpty ? name : 'Account')
                                      : 'Sign in',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  _MenuRow(
                    icon: signedIn
                        ? Icons.logout_rounded
                        : Icons.view_in_ar_outlined,
                    label: signedIn ? 'Sign out' : 'Sign in',
                    position: _GroupPos.bottom,
                    compact: false,
                    muted: !signedIn,
                    onTap: signedIn
                        ? () async {
                            final nav = Navigator.of(context);
                            nav.pop();
                            await YtAuthService.instance.signOut();
                          }
                        : () => _push(context, const YtLoginScreen()),
                  ),
                ],
              );
            }),
            const SizedBox(height: 12),

            // ── Explore & Settings group ──────────────────────────────────
            _MenuRow(
              icon: Icons.hub_outlined,
              label: 'Explore',
              position: _GroupPos.top,
              onTap: () => _push(context, const ExploreScreen()),
            ),
            const SizedBox(height: 3),
            _MenuRow(
              icon: Icons.settings_outlined,
              label: 'Settings',
              position: _GroupPos.bottom,
              onTap: () => _push(context, const SettingsScreen()),
            ),
            const SizedBox(height: 16),

            // ── Footer ────────────────────────────────────────────────────
            Text(
              _version.isEmpty ? 'Ember' : 'Ember ($_version)',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Material 3 Expressive',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _GroupPos { single, top, middle, bottom }

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final _GroupPos position;
  final VoidCallback onTap;
  final bool compact;
  final bool muted;

  const _MenuRow({
    required this.icon,
    required this.label,
    required this.position,
    required this.onTap,
    this.compact = false,
    this.muted = false,
  });

  BorderRadius get _radius => switch (position) {
        _GroupPos.single => BorderRadius.circular(20),
        _GroupPos.top => const BorderRadius.vertical(
            top: Radius.circular(20),
            bottom: Radius.circular(6),
          ),
        _GroupPos.middle => BorderRadius.circular(6),
        _GroupPos.bottom => const BorderRadius.vertical(
            top: Radius.circular(6),
            bottom: Radius.circular(20),
          ),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = muted ? cs.onSurfaceVariant : cs.onSurface;
    return _MenuCard(
      borderRadius: _radius,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 18,
          vertical: compact ? 13 : 16,
        ),
        child: Row(
          children: [
            Icon(icon, color: fg, size: compact ? 20 : 22),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: (compact
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.titleMedium)
                    ?.copyWith(
                  color: fg,
                  fontWeight: compact ? FontWeight.w500 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final Widget child;

  const _MenuCard({
    required this.borderRadius,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _ScallopedAvatar extends StatelessWidget {
  final Color color;
  final Color iconColor;
  final IconData icon;

  const _ScallopedAvatar({
    required this.color,
    required this.iconColor,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: const _CookieClipper(lobes: 12),
      child: Container(
        width: 58,
        height: 58,
        color: color,
        alignment: Alignment.center,
        child: Icon(icon, size: 28, color: iconColor),
      ),
    );
  }
}

class _CookieClipper extends CustomClipper<Path> {
  final int lobes;
  const _CookieClipper({required this.lobes});

  @override
  Path getClip(Size size) {
    final path = Path();
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outer = math.min(cx, cy);
    final inner = outer * 0.88;
    const steps = 96;
    for (var i = 0; i <= steps; i++) {
      final t = (i / steps) * 2 * math.pi;
      final r = inner + (outer - inner) * (0.5 + 0.5 * math.cos(lobes * t));
      final x = cx + r * math.cos(t);
      final y = cy + r * math.sin(t);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_CookieClipper oldClipper) => oldClipper.lobes != lobes;
}
