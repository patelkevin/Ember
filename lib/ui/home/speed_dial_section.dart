// ui/home/speed_dial_section.dart
//
// Swipeable 3x3 "Speed dial" quick-play grid for the Home screen, backed by
// real data (YT home feed songs, listening history, and liked songs).

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/library_service.dart';
import '../../services/listening_history_service.dart';
import '../../services/thumb_util.dart';
import '../../services/yt_music_service.dart';
import '../app_theme.dart';
import '../ui_helpers.dart';

class SpeedDialEntry {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnail;
  final Duration? duration;

  const SpeedDialEntry({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnail,
    this.duration,
  });
}

List<SpeedDialEntry> buildSpeedDialEntries(List<YtHomeShelf> ytShelves) {
  final out = <SpeedDialEntry>[];
  final seen = <String>{};

  void add(
    String id,
    String title,
    String artist,
    String thumb,
    Duration? dur,
  ) {
    if (id.isEmpty || title.isEmpty || !seen.add(id)) return;
    out.add(SpeedDialEntry(
      videoId: id,
      title: prettyTitle(title),
      artist: prettyTitle(artist),
      thumbnail: thumb,
      duration: dur,
    ));
  }

  for (final h in ListeningHistoryService.recent(limit: 20)) {
    add(h.videoId, h.title, h.artist, h.thumbnail, null);
  }
  for (final t in LibraryService.getLiked()) {
    add(t.videoId, t.title, t.artist, t.thumbnail, t.durationValue);
  }
  for (final shelf in ytShelves) {
    if (shelf.kind == YtHomeShelfKind.songs) {
      for (final s in shelf.songs) {
        add(s.videoId, s.title, s.artists.join(', '), s.thumbnail, null);
      }
    }
  }
  return out.take(27).toList();
}

class SpeedDialSection extends StatefulWidget {
  final List<SpeedDialEntry> entries;

  const SpeedDialSection({super.key, required this.entries});

  @override
  State<SpeedDialSection> createState() => _SpeedDialSectionState();
}

class _SpeedDialSectionState extends State<SpeedDialSection> {
  final PageController _pager = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _playEntry(SpeedDialEntry e) {
    AppHaptics.light();
    Get.find<PlayerController>().playWithRecommendations(
      e.videoId,
      title: e.title,
      artist: e.artist,
      thumbnail: e.thumbnail,
      duration: e.duration,
    );
  }

  void _shuffleAll() {
    if (widget.entries.isEmpty) return;
    AppHaptics.medium();
    final shuffled = List<SpeedDialEntry>.from(widget.entries)..shuffle();
    final first = shuffled.first;
    Get.find<PlayerController>().playWithRecommendations(
      first.videoId,
      title: first.title,
      artist: first.artist,
      thumbnail: first.thumbnail,
      duration: first.duration,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final entries = widget.entries;
    if (entries.isEmpty) return const SizedBox.shrink();

    final pageCount = (entries.length / 9).ceil().clamp(1, 3);
    final safePage = _page.clamp(0, pageCount - 1);

    final w = MediaQuery.sizeOf(context).width;
    final gridW = w - AppSpacing.screenMargin * 2;
    const spacing = 10.0;
    final tileW = (gridW - spacing * 2) / 3;
    final gridH = tileW * 3 + spacing * 2;

    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header: "Speed dial" + circular arrow button ───────────────
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.screenMargin,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Speed dial',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Material(
                  color: cs.secondary,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      AppHaptics.selection();
                      final next = (safePage + 1) % pageCount;
                      _pager.animateToPage(
                        next,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                      );
                    },
                    child: SizedBox(
                      width: 44,
                      height: 32,
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 22,
                        color: cs.onSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ── Swipeable 3x3 grid + floating Shuffle button ──────────────
          SizedBox(
            height: gridH,
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pager,
                  itemCount: pageCount,
                  onPageChanged: (p) => setState(() => _page = p),
                  itemBuilder: (_, pageIdx) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.screenMargin,
                      ),
                      child: GridView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: spacing,
                          crossAxisSpacing: spacing,
                          childAspectRatio: 1,
                        ),
                        itemCount: 9,
                        itemBuilder: (_, cellIdx) {
                          final dataIdx = pageIdx * 9 + cellIdx;
                          if (dataIdx >= entries.length) {
                            return const SizedBox.shrink();
                          }
                          final e = entries[dataIdx];
                          return _SpeedDialTile(
                            entry: e,
                            onTap: () => _playEntry(e),
                          );
                        },
                      ),
                    );
                  },
                ),
                // Right-edge floating shuffle squircle matching mockup.
                Positioned(
                  right: AppSpacing.screenMargin - 4,
                  top: gridH / 2 - 26,
                  child: Material(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(16),
                    elevation: 4,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _shuffleAll,
                      child: SizedBox(
                        width: 54,
                        height: 54,
                        child: Icon(
                          Icons.shuffle_rounded,
                          size: 24,
                          color: cs.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Page indicator dots ───────────────────────────────────────
          if (pageCount > 1) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < pageCount; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == safePage
                          ? cs.onSurface
                          : cs.onSurface.withValues(alpha: 0.30),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SpeedDialTile extends StatelessWidget {
  final SpeedDialEntry entry;
  final VoidCallback onTap;

  const _SpeedDialTile({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final thumb = sizedThumb(entry.thumbnail, ThumbnailSize.card);
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (thumb.isNotEmpty)
              CachedNetworkImage(
                imageUrl: thumb,
                fit: BoxFit.cover,
                memCacheWidth: 360,
                memCacheHeight: 360,
                errorWidget: (_, __, ___) => _fallback(cs),
              )
            else
              _fallback(cs),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0x00000000),
                    Color(0xB8000000),
                  ],
                  stops: [0.0, 0.50, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 7,
              child: Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      shadows: const [
                        Shadow(
                          color: Color(0xAA000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(ColorScheme cs) => Container(
        color: cs.surfaceContainerHigh,
        child: Icon(Icons.music_note_rounded, color: cs.onSurfaceVariant),
      );
}
