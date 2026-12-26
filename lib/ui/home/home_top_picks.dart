part of 'home_screen.dart';

// ── Top Picks for You ────────────────────────────────────────────────────────

class TopPickItem {
  final String label;
  final String title;
  final String subtitle;
  final String imageUrl;
  final YtHomeCard? ytCard;
  final Mix? mix;

  const TopPickItem({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    this.ytCard,
    this.mix,
  });
}

/// Builds the "Top Picks for You" items from the YouTube Music feed's card
/// shelves when available, falling back to local [mixes] otherwise.
List<TopPickItem> buildTopPicksItems(
    List<YtHomeShelf> ytShelves, List<Mix> mixes) {
  final ytItems = <TopPickItem>[];
  final seenIds = <String>{};
  for (final shelf in ytShelves) {
    if (shelf.kind != YtHomeShelfKind.cards) continue;
    for (final c in shelf.cards) {
      if (!seenIds.add(c.id)) continue;
      ytItems.add(TopPickItem(
        label: c.kind == YtHomeCardKind.album ? 'Album' : shelf.title,
        title: c.title,
        subtitle: c.subtitle,
        imageUrl: sizedThumb(c.thumbnail, ThumbnailSize.art),
        ytCard: c,
      ));
      if (ytItems.length >= 6) break;
    }
    if (ytItems.length >= 6) break;
  }
  if (ytItems.isNotEmpty) return ytItems;

  return mixes
      .take(5)
      .map((m) => TopPickItem(
            label: 'Made for you',
            title: m.title,
            subtitle: 'Mix · ${m.trackCount} songs',
            imageUrl: m.image,
            mix: m,
          ))
      .toList();
}

class TopPicksCarousel extends StatelessWidget {
  final List<TopPickItem> items;
  const TopPicksCarousel({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final cardWidth = (screenW * 0.75).clamp(240.0, 340.0);
    final cardHeight = cardWidth * 1.25; // 4:5 aspect ratio

    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: AppSpacing.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'Top Picks for You'),
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin),
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: AppSpacing.rowGap),
              itemBuilder: (_, i) => _TallPickCard(
                item: items[i],
                width: cardWidth,
                height: cardHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lazy, cached single-cover resolver for Top Picks playlist cards.
///
/// YouTube Music bakes a 2x2 collage into many playlist thumbnails (both
/// "From your library" and "From the community"). This cache resolves the
/// playlist's first track artwork lazily ONLY for visible cards, caches it in
/// memory + AppPrefs, and deduplicates concurrent fetches.
class _PlaylistSingleCoverCache {
  _PlaylistSingleCoverCache._();

  static const _prefPrefix = 'tpCover_';
  static final Map<String, String> _mem = <String, String>{};
  static final Map<String, Future<String?>> _inFlight =
      <String, Future<String?>>{};

  /// Synchronous lookup: returns a cached single-cover URL, or `null` if not
  /// yet resolved.
  static String? peek(String playlistId) {
    if (playlistId.isEmpty) return null;
    final mem = _mem[playlistId];
    if (mem != null) return mem.isEmpty ? null : mem;
    try {
      if (Hive.isBoxOpen('AppPrefs')) {
        final stored = Hive.box('AppPrefs').get('$_prefPrefix$playlistId');
        if (stored is String && stored.isNotEmpty) {
          _mem[playlistId] = stored;
          return stored;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> resolve(String playlistId) {
    final cached = peek(playlistId);
    if (cached != null) return Future.value(cached);
    final existing = _inFlight[playlistId];
    if (existing != null) return existing;

    late final Future<String?> future;
    future = _fetchFirstTrackArt(playlistId).whenComplete(() {
      if (identical(_inFlight[playlistId], future)) {
        _inFlight.remove(playlistId);
      }
    });
    _inFlight[playlistId] = future;
    return future;
  }

  static Future<String?> _fetchFirstTrackArt(String playlistId) async {
    try {
      // 1. Check local library playlists first (instant, zero network calls).
      final cleanId = playlistId.startsWith('VL')
          ? playlistId.substring(2)
          : playlistId;
      for (final local in LibraryService.getPlaylists()) {
        if ((local.id == playlistId || local.id == cleanId) &&
            local.tracks.isNotEmpty) {
          final firstArt = local.tracks.first.thumbnail;
          if (firstArt.isNotEmpty) {
            final sized = sizedThumb(firstArt, ThumbnailSize.art);
            _mem[playlistId] = sized;
            return sized;
          }
        }
      }

      // 2. Otherwise fetch the YouTube playlist lazily and use its first track.
      final pl = await YtMusicService.playlist(playlistId);
      if (pl == null || pl.tracks.isEmpty) return null;
      final firstArt = pl.tracks.first.thumbnail;
      if (firstArt.isEmpty) return null;
      final sized = sizedThumb(firstArt, ThumbnailSize.art);
      _mem[playlistId] = sized;
      try {
        if (Hive.isBoxOpen('AppPrefs')) {
          Hive.box('AppPrefs').put('$_prefPrefix$playlistId', sized);
        }
      } catch (_) {}
      return sized;
    } catch (_) {
      return null;
    }
  }
}

class _TallPickCard extends StatefulWidget {
  final TopPickItem item;
  final double width;
  final double height;
  const _TallPickCard({
    required this.item,
    required this.width,
    required this.height,
  });

  @override
  State<_TallPickCard> createState() => _TallPickCardState();
}

class _TallPickCardState extends State<_TallPickCard> {
  String? _resolvedPlaylistCover;

  bool get _isPlaylistCard =>
      widget.item.ytCard != null &&
      widget.item.ytCard!.kind == YtHomeCardKind.playlist;

  @override
  void initState() {
    super.initState();
    _initCover();
  }

  @override
  void didUpdateWidget(covariant _TallPickCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.ytCard?.id != widget.item.ytCard?.id ||
        oldWidget.item.imageUrl != widget.item.imageUrl) {
      _resolvedPlaylistCover = null;
      _initCover();
    }
  }

  void _initCover() {
    if (!_isPlaylistCard) return;
    final id = widget.item.ytCard!.id;
    final cached = _PlaylistSingleCoverCache.peek(id);
    if (cached != null) {
      _resolvedPlaylistCover = cached;
      return;
    }
    _PlaylistSingleCoverCache.resolve(id).then((url) {
      if (!mounted || url == null || url.isEmpty) return;
      setState(() => _resolvedPlaylistCover = url);
    });
  }

  Color _fallbackCardColor(ColorScheme cs) {
    final hash = widget.item.title.hashCode.abs();
    final palette = <Color>[
      cs.primaryContainer,
      cs.secondaryContainer,
      cs.tertiaryContainer,
      cs.surfaceContainerHighest,
    ];
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final coverUrl =
        _isPlaylistCard ? (_resolvedPlaylistCover ?? '') : item.imageUrl;
    final cardBg = _fallbackCardColor(cs);

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 2,
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (item.ytCard != null) {
              _openHomeCard(context, item.ytCard!);
            } else if (item.mix != null) {
              _openMix(context, item.mix!);
            }
          },
          onLongPress: item.mix != null
              ? () => _showMixActions(context, item.mix!)
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [
                    ...previous,
                    if (current != null) current,
                  ],
                ),
                child: coverUrl.isNotEmpty
                    ? _CoverImage(
                        key: ValueKey(coverUrl),
                        url: coverUrl,
                        width: widget.width,
                      )
                    : ColoredBox(
                        key: const ValueKey('tp-plain'),
                        color: cardBg,
                      ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.70),
                      Colors.black.withValues(alpha: 0.96),
                    ],
                    stops: const [0.18, 0.56, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.label.isNotEmpty)
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (item.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverImage extends StatelessWidget {
  final String url;
  final double width;
  const _CoverImage({super.key, required this.url, this.width = 300});

  @override
  Widget build(BuildContext context) {
    final fallback =
        ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh);
    if (url.isEmpty) return fallback;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return CachedNetworkImage(
      imageUrl: sizedThumb(url, ThumbnailSize.art),
      fit: BoxFit.cover,
      memCacheWidth: (width * dpr).round().clamp(1, 2048),
      placeholder: (_, __) => fallback,
      errorWidget: (_, __, ___) => fallback,
    );
  }
}

class _TopPicksSkeleton extends StatelessWidget {
  const _TopPicksSkeleton();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cardWidth =
        (MediaQuery.sizeOf(context).width * 0.75).clamp(240.0, 340.0);
    final cardHeight = cardWidth * 1.25;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: AppSpacing.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'Top Picks for You'),
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin),
              itemCount: 2,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: AppSpacing.rowGap),
              itemBuilder: (_, __) => Container(
                width: cardWidth,
                height: cardHeight,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

