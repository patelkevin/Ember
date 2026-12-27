part of 'home_screen.dart';

// ── Shared Home Section Header ("Title" + pill ">") ──────────────────────────

class _HomeSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onMore;

  const _HomeSectionHeader({
    required this.title,
    this.subtitle,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        0,
        AppSpacing.screenMargin,
        12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onMore != null) ...[
            const SizedBox(width: 12),
            Material(
              color: cs.secondary,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  AppHaptics.selection();
                  onMore!();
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
        ],
      ),
    );
  }
}

// ── Subtle right-edge fade for horizontal carousels ──────────────────────────

class _HorizontalEdgeFade extends StatelessWidget {
  final Widget child;
  const _HorizontalEdgeFade({required this.child});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0.0, 0.88, 1.0],
      ).createShader(bounds),
      child: child,
    );
  }
}

// ── 4-row Horizontal Song Columns ("Song mixes", "Covers and remixes") ───────

class _SongColumnsShelf extends StatefulWidget {
  final String title;
  final List<RecommendedTrack> tracks;
  const _SongColumnsShelf({required this.title, required this.tracks});

  @override
  State<_SongColumnsShelf> createState() => _SongColumnsShelfState();
}

class _SongColumnsShelfState extends State<_SongColumnsShelf> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _advance(double step) {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 0) return;
    final target = _scroll.offset >= max - 8
        ? 0.0
        : (_scroll.offset + step).clamp(0.0, max);
    _scroll.animateTo(
      target,
      duration: AppMotion.standard,
      curve: AppMotion.emphasizedDecelerate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pc = Get.find<PlayerController>();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tracks = widget.tracks;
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
          _HomeSectionHeader(
            title: widget.title,
            onMore: colCount > 1 ? () => _advance(colWidth + 8) : null,
          ),
          SizedBox(
            height: rowHeight * rowsPerCol,
            child: ListView.separated(
              controller: _scroll,
              physics: const BouncingScrollPhysics(),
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
                            child: Obx(() {
                              final t = tracks[i];
                              final isCurrent =
                                  pc.currentSong.value?.id == t.videoId;
                              final meta = t.duration.isNotEmpty
                                  ? '${prettyTitle(t.artist)} · ${t.duration}'
                                  : prettyTitle(t.artist);
                              return Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => pc.playAllMedia(
                                    tracks.map((x) => x.toMediaItem()).toList(),
                                    startIndex: i,
                                  ),
                                  onLongPress: () =>
                                      _openTrackActions(context, t),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        ArtImage(
                                          url: sizedThumb(
                                              t.thumbnail, ThumbnailSize.tile),
                                          size: 48,
                                          radius: 10,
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
                                                prettyTitle(t.title),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.bodyLarge
                                                    ?.copyWith(
                                                  fontWeight: isCurrent
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: cs.onSurface,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                meta,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme.bodyMedium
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
                                          onPressed: () =>
                                              _openTrackActions(context, t),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),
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
    this.cardSize = 148,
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
      cardSize: 148,
      children: playlists.map((pl) {
        return SizedBox(
          width: 148,
          child: Pressable(
            pressedScale: 0.96,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PlaylistDetailScreen(playlistId: pl.id))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 148,
                  height: 148,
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

class _Carousel extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final double cardSize;
  const _Carousel({
    required this.title,
    required this.children,
    this.subtitle,
    this.cardSize = 148,
  });

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _advance() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    if (max <= 0) return;
    final step = (widget.cardSize + AppSpacing.rowGap) * 2;
    final target = _scroll.offset >= max - 8
        ? 0.0
        : (_scroll.offset + step).clamp(0.0, max);
    _scroll.animateTo(
      target,
      duration: AppMotion.standard,
      curve: AppMotion.emphasizedDecelerate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HomeSectionHeader(
            title: widget.title,
            subtitle: widget.subtitle,
            onMore: widget.children.length > 2 ? _advance : null,
          ),
          _HorizontalEdgeFade(
            child: SizedBox(
              height: widget.cardSize + 16 + 40 * textScale,
              child: ListView.separated(
                controller: _scroll,
                physics: const BouncingScrollPhysics(),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.screenMargin),
                itemCount: widget.children.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: AppSpacing.rowGap),
                itemBuilder: (_, i) => widget.children[i],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
