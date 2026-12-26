// podcast/ui/podcast_nav_bar.dart
//
// Podcast Mode's navigation (spec §14): Home · Discover · Search · Following ·
// Library. Independently implemented — it does NOT extend kNavDestinations or
// FloatingNavBar, so Music Mode's four-slot dock and its gliding pill are
// untouched and can change without dragging podcasts along.
//
// It follows the same visual language: a glass pill, a single indicator that
// glides between slots, an active icon that scales up with its label.

import 'package:flutter/material.dart';

import '../../ui/app_theme.dart';

class PodcastDestination {
  final IconData icon;
  final String label;
  const PodcastDestination(this.icon, this.label);
}

/// Four destinations. "Following" used to be its own tab AND the first chip
/// of Library — the same list reachable two ways, which read as two features.
/// It now lives only in Library, where saved/downloaded/history already are.
const List<PodcastDestination> kPodcastDestinations = [
  PodcastDestination(Icons.home_rounded, 'Home'),
  PodcastDestination(Icons.explore_rounded, 'Discover'),
  PodcastDestination(Icons.search_rounded, 'Search'),
  PodcastDestination(Icons.video_library_rounded, 'Library'),
];

class PodcastNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const PodcastNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: true,
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: (i) {
              AppHaptics.selection();
              onTap(i);
            },
            destinations: kPodcastDestinations
                .map(
                  (d) => NavigationDestination(
                    icon: Icon(d.icon),
                    label: d.label,
                  ),
                )
                .toList(growable: false),
          ),
        ),
      ),
    );
  }
}

/// Desktop rail for Podcast Mode, mirroring DesktopSidebar's language without
/// touching it (that widget is bound to the music nav set).
class PodcastSidebar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool collapsed;

  /// Placed under the nav items — the mode switch back to Music.
  final Widget? footer;

  const PodcastSidebar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.collapsed = false,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      width: collapsed ? 72 : 220,
      color: cs.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 0 : 20, vertical: 24),
            child: collapsed
                ? Center(
                    child: Icon(Icons.podcasts_rounded,
                        color: cs.primary, size: 24))
                : Text('Podcasts',
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface)),
          ),
          for (var i = 0; i < kPodcastDestinations.length; i++)
            _SidebarItem(
              dest: kPodcastDestinations[i],
              selected: i == currentIndex,
              collapsed: collapsed,
              onTap: () => onTap(i),
            ),
          const Spacer(),
          if (footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                  collapsed ? 8 : 16, 0, collapsed ? 8 : 16, 20),
              child: footer!,
            ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  final PodcastDestination dest;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.dest,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final active = widget.selected;
    final collapsed = widget.collapsed;
    final bg = active
        ? cs.primary.withValues(alpha: 0.22)
        : (_hover ? cs.onSurface.withValues(alpha: 0.06) : Colors.transparent);
    final iconColor = active ? cs.onSurface : cs.onSurfaceVariant;

    final body = collapsed
        ? Center(child: Icon(widget.dest.icon, size: 22, color: iconColor))
        : Row(children: [
            Icon(widget.dest.icon, size: 22, color: iconColor),
            const SizedBox(width: 14),
            Flexible(
              child: Text(widget.dest.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? cs.onSurface : cs.onSurfaceVariant)),
            ),
          ]);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          margin:
              EdgeInsets.symmetric(horizontal: collapsed ? 10 : 12, vertical: 3),
          padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : 14, vertical: 12),
          decoration: BoxDecoration(
              color: bg, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: collapsed
              ? Tooltip(message: widget.dest.label, child: body)
              : body,
        ),
      ),
    );
  }
}
