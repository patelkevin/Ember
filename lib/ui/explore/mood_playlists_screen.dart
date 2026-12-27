// ui/explore/mood_playlists_screen.dart
//
// Displays the real paginated playlists inside a YouTube Music mood or genre
// category (`FEmusic_moods_and_genres_category`). Tapping a playlist opens
// [YtPlaylistDetailScreen] so playback goes through the normal player.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';

import '../../services/album_service.dart';
import '../../services/explore_service.dart';
import '../home/yt_playlist_detail_screen.dart';
import '../search/album_detail_screen.dart';
import '../widgets/shimmer_placeholder.dart';

class MoodPlaylistsScreen extends StatefulWidget {
  const MoodPlaylistsScreen({
    super.key,
    required this.category,
    this.loader,
  });

  final ExploreMoodCategory category;
  final Future<ExploreMoodPlaylistsPage> Function(String? continuation)? loader;

  @override
  State<MoodPlaylistsScreen> createState() => _MoodPlaylistsScreenState();
}

class _MoodPlaylistsScreenState extends State<MoodPlaylistsScreen> {
  final _scrollController = ScrollController();
  final _playlists = <ExploreMoodPlaylist>[];
  final _seenIds = <String>{};

  String? _banner;
  String? _continuation;
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadInitial();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || _continuation == null || _continuation!.isEmpty) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<ExploreMoodPlaylistsPage> _fetch(String? cont) {
    if (widget.loader != null) return widget.loader!(cont);
    return ExploreService.loadMoodPlaylists(
      widget.category,
      continuation: cont,
    );
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _failed = false;
      _playlists.clear();
      _seenIds.clear();
      _continuation = null;
    });
    try {
      final page = await _fetch(null);
      if (!mounted) return;
      for (final p in page.playlists) {
        if (_seenIds.add(p.playlistId)) _playlists.add(p);
      }
      setState(() {
        _banner = page.banner ?? _banner;
        _continuation = page.continuation;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (token == null || token.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetch(token);
      if (!mounted) return;
      for (final p in page.playlists) {
        if (_seenIds.add(p.playlistId)) _playlists.add(p);
      }
      setState(() {
        _continuation = page.continuation;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _continuation = null;
      });
    }
  }

  void _openItem(ExploreMoodPlaylist item) {
    if (item.playlistId.startsWith('MPREb_')) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AlbumDetailScreen(
            album: Album(
              browseId: item.playlistId,
              title: item.title,
              artist: item.subtitle,
              year: '',
              thumbnail: item.thumbnail,
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => YtPlaylistDetailScreen(
          playlistId: item.playlistId,
          title: item.title,
          thumbnail: item.thumbnail,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final topPad = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom;
    final accent = widget.category.color;

    return Scaffold(
      backgroundColor: cs.surface,
      body: EmberRefreshIndicator(
        onRefresh: _loadInitial,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 210 + topPad,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_banner != null && _banner!.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: _banner!,
                        fit: BoxFit.cover,
                        memCacheWidth: 900,
                        errorWidget: (_, __, ___) =>
                            _gradientBackdrop(accent, cs),
                      )
                    else
                      _gradientBackdrop(accent, cs),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.45),
                            Colors.black.withValues(alpha: 0.2),
                            cs.surface.withValues(alpha: 0.92),
                            cs.surface,
                          ],
                          stops: const [0.0, 0.4, 0.85, 1.0],
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, topPad + 8, 20, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            button: true,
                            label: 'Back',
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Material(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () =>
                                        Navigator.of(context).maybePop(),
                                    child: const SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Icon(
                                        Icons.arrow_back_rounded,
                                        color: Colors.white,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.category.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      theme.textTheme.displaySmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                                if (_playlists.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_playlists.length} playlists',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_loading)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                sliver: SliverGrid.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: 6,
                  itemBuilder: (_, __) => const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ShimmerBox(
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: 18,
                        ),
                      ),
                      SizedBox(height: 8),
                      ShimmerBox(width: 120, height: 14, borderRadius: 6),
                      SizedBox(height: 4),
                      ShimmerBox(width: 80, height: 11, borderRadius: 6),
                    ],
                  ),
                ),
              )
            else if (_failed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24, vertical: 64),
                  child: Column(
                    children: [
                      Icon(Icons.cloud_off_rounded,
                          size: 48, color: cs.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(
                        'Could not load playlists',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.tonal(
                        onPressed: _loadInitial,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_playlists.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 24, vertical: 64),
                  child: Text(
                    'No playlists found for ${widget.category.title}.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomPad),
                sliver: SliverGrid.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: _playlists.length,
                  itemBuilder: (_, i) {
                    final item = _playlists[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => _openItem(item),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 1,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: item.thumbnail.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: item.thumbnail,
                                      memCacheWidth: 420,
                                      memCacheHeight: 420,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _placeholder(cs),
                                    )
                                  : _placeholder(cs),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: cs.onSurface,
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
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (_loadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 28),
                  child: Center(
                      child: EmberLoadingIndicator(size: 36, contained: true)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _gradientBackdrop(Color accent, ColorScheme cs) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.85),
              cs.primaryContainer,
              cs.surface,
            ],
          ),
        ),
      );

  Widget _placeholder(ColorScheme cs) => Container(
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.queue_music_rounded,
            size: 36, color: cs.onSurfaceVariant),
      );
}
