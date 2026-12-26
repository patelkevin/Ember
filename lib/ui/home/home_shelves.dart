part of 'home_screen.dart';

// ── 4-row Horizontal Song Columns ("Recents", "Your Top Songs") ──────────────

class _SongColumnsShelf extends StatelessWidget {
  final String title;
  final List<RecommendedTrack> tracks;
  const _SongColumnsShelf({required this.title, required this.tracks});

  @override
  Widget build(BuildContext context) {
    final pc = Get.find<PlayerController>();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final colCount = (tracks.length / 4).ceil();
    final rowsPerCol = tracks.length.clamp(1, 4);
    final colWidth = (MediaQuery.sizeOf(context).width - 64).clamp(240.0, 360.0);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final rowHeight = 64 * textScale;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title),
          SizedBox(
            height: rowHeight * rowsPerCol,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin - 12),
              itemCount: colCount,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, col) {
                final start = col * 4;
                final end = (start + 4).clamp(0, tracks.length);
                return SizedBox(
                  width: colWidth,
                  child: Column(
                    children: [
                      for (var i = start; i < end; i++)
                        SizedBox(
                          height: rowHeight,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Material(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => pc.playAllMedia(
                                  tracks.map((t) => t.toMediaItem()).toList(),
                                  startIndex: i,
                                ),
                                onLongPress: () =>
                                    _openTrackActions(context, tracks[i]),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      ArtImage(
                                        url: sizedThumb(tracks[i].thumbnail,
                                            ThumbnailSize.tile),
                                        size: 48,
                                        radius: AppRadius.sm,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              prettyTitle(tracks[i].title),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyLarge
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w500,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              prettyTitle(tracks[i].artist),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Track options',
                                        icon: Icon(Icons.more_vert_rounded,
                                            color: cs.onSurfaceVariant,
                                            size: 20),
                                        onPressed: () => _openTrackActions(
                                            context, tracks[i]),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _openTrackActions(BuildContext context, RecommendedTrack t) {
    showTrackActionsSheet(
      context,
      videoId: t.videoId,
      title: t.title,
      artist: t.artist,
      thumbnail: t.thumbnail,
      duration: t.durationValue == Duration.zero ? null : t.durationValue,
    );
  }
}

// ── Shelves ──────────────────────────────────────────────────────────────────

class _TrackShelf extends StatelessWidget {
  final String title;
  final String? subtitle;
  final double cardSize;
  final List<RecommendedTrack> tracks;
  const _TrackShelf({
    required this.title,
    required this.tracks,
    this.subtitle,
    this.cardSize = 140,
  });

  @override
  Widget build(BuildContext context) {
    final pc = Get.find<PlayerController>();
    return _Carousel(
      title: title,
      subtitle: subtitle,
      cardSize: cardSize,
      children: [
        for (var i = 0; i < tracks.length; i++)
          ArtCard(
            imageUrl: sizedThumb(tracks[i].thumbnail, ThumbnailSize.card),
            title: tracks[i].title,
            subtitle: tracks[i].artist,
            size: cardSize,
            onTap: () => pc.playAllMedia(
                tracks.map((t) => t.toMediaItem()).toList(),
                startIndex: i),
            onLongPress: () => showTrackActionsSheet(
              context,
              videoId: tracks[i].videoId,
              title: tracks[i].title,
              artist: tracks[i].artist,
              thumbnail: tracks[i].thumbnail,
              duration: tracks[i].durationValue == Duration.zero
                  ? null
                  : tracks[i].durationValue,
            ),
          ),
      ],
    );
  }
}

class _PlaylistsRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final playlists = LibraryService.getPlaylists();
    if (playlists.isEmpty) return const SizedBox.shrink();
    return _Carousel(
      title: 'Your playlists',
      cardSize: 152,
      children: playlists.map((pl) {
        return SizedBox(
          width: 152,
          child: Pressable(
            pressedScale: 0.96,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PlaylistDetailScreen(playlistId: pl.id))),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 152,
                    height: 152,
                    child: PlaylistMosaic(playlist: pl),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    prettyTitle(pl.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${pl.tracks.length} ${pl.tracks.length == 1 ? 'song' : 'songs'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
      }).toList(),
    );
  }
}

void _showMixActions(BuildContext context, Mix mix) {
  final pc = Get.find<PlayerController>();
  final tracks = mix.tracks;

  void run(void Function(List<MediaItem>) play) {
    final cs = Theme.of(context).colorScheme;
    Navigator.pop(context);
    if (tracks.isEmpty) {
      Get.snackbar('Mix unavailable', 'This mix has no tracks right now.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: cs.surfaceContainerHigh,
          colorText: cs.onSurface,
          duration: const Duration(seconds: 2));
      return;
    }
    play(tracks.map((t) => t.toMediaItem()).toList());
  }

  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(mix.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: cs.onSurface)),
              subtitle: Text('${mix.trackCount} songs',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant)),
            ),
            const Divider(height: 8),
            ListTile(
              leading: Icon(Icons.play_arrow_rounded, color: cs.onSurface),
              title: Text('Play all',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: cs.onSurface)),
              onTap: () => run(pc.playAllMedia),
            ),
            ListTile(
              leading: Icon(Icons.shuffle_rounded, color: cs.onSurface),
              title: Text('Shuffle play',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(color: cs.onSurface)),
              onTap: () => run(pc.playShuffledMedia),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Carousel extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final double cardSize;
  const _Carousel({
    required this.title,
    required this.children,
    this.subtitle,
    this.cardSize = 140,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title, subtitle: subtitle),
          SizedBox(
            height: cardSize + 16 + 40 * textScale,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin),
              itemCount: children.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: AppSpacing.rowGap),
              itemBuilder: (_, i) => children[i],
            ),
          ),
        ],
      ),
    );
  }
}
