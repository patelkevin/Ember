// ui/shell/floating_nav_bar.dart
//
// Material 3 Expressive floating dock: centered compact pill containing
// Home & Library tabs paired with a detached circular Search button.

import 'package:flutter/material.dart';

import '../app_theme.dart';

class NavDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const NavDestination(this.icon, this.selectedIcon, this.label);
}

const List<NavDestination> kNavDestinations = [
  NavDestination(Icons.home_outlined, Icons.home_rounded, 'Home'),
  NavDestination(Icons.search_rounded, Icons.search_rounded, 'Search'),
  NavDestination(
      Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
  NavDestination(
      Icons.queue_music_outlined, Icons.queue_music_rounded, 'Queue'),
];

/// Side and bottom inset shared by the floating nav and mini player.
const double kDockInset = 10;

class FloatingNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final searchSelected = currentIndex == 1;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Centered compact pill: Home + Library ──────────────────────
        Container(
          height: 58,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(29),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PillTab(
                selected: currentIndex == 0,
                icon: Icons.home_rounded,
                label: 'Home',
                onTap: () {
                  AppHaptics.selection();
                  onTap(0);
                },
              ),
              const SizedBox(width: 4),
              _PillTab(
                selected: currentIndex == 2,
                icon: Icons.library_music_rounded,
                label: 'Library',
                onTap: () {
                  AppHaptics.selection();
                  onTap(2);
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),

        // ── Detached circular Search button ────────────────────────────
        Semantics(
          button: true,
          selected: searchSelected,
          label: 'Search',
          child: Material(
            color: searchSelected
                ? cs.surfaceContainerHigh
                : cs.surfaceContainerLow,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                AppHaptics.selection();
                onTap(1);
              },
              child: SizedBox(
                width: 58,
                height: 58,
                child: Icon(
                  Icons.search_rounded,
                  size: 24,
                  color: cs.onSurface.withValues(alpha: 0.88),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PillTab extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PillTab({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = selected
        ? cs.onSurface.withValues(alpha: 0.88)
        : cs.onSurface.withValues(alpha: 0.68);

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? cs.surfaceContainerHigh : Colors.transparent,
        borderRadius: BorderRadius.circular(23),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: selected ? 20 : 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    Icon(icon, size: 20, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
