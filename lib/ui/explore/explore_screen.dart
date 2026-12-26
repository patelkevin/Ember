// ui/explore/explore_screen.dart
//
// Fully live Explore screen: grouped moods & genres, regional trending charts
// (songs, videos, artists), and new releases (albums & singles). Uses
// stale-while-revalidate Hive caching, rotating subsets between visits,
// pull-to-refresh, and hides any empty section cleanly.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/album_service.dart';
import '../../services/explore_service.dart';
import '../artist/artist_screen.dart';
import '../search/album_detail_screen.dart';
import '../widgets/account_sheet.dart';
import '../widgets/shimmer_placeholder.dart';
import 'mood_playlists_screen.dart';

/// Incremented each time Explore is opened in a fresh visit so rotating
/// subsets feel alive while remaining stable during a single screen session.
int _exploreVisitCounter = 0;

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    super.key,
    this.moodsLoader,
    this.chartsLoader,
    this.releasesLoader,
    this.disableCache = false,
  });

  final Future<ExploreCacheResult<List<ExploreMoodGroup>>> Function(
      {bool forceRefresh})? moodsLoader;
  final Future<ExploreCacheResult<ExploreChartsData>> Function(
      {bool forceRefresh})? chartsLoader;
  final Future<ExploreCacheResult<List<ExploreReleaseItem>>> Function(
      {bool forceRefresh})? releasesLoader;
  final bool disableCache;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

enum _ChartTab { songs, videos, artists }

class _ExploreScreenState extends State<ExploreScreen> {
  late int _visitSeed;
  List<ExploreMoodGroup> _moodGroups = const [];
  ExploreChartsData? _charts;
  List<ExploreReleaseItem> _releases = const [];
  _ChartTab _chartTab = _ChartTab.songs;

  bool _loading = true;
  bool _showingSaved = false;

  @override
  void initState() {
    super.initState();
    _visitSeed = _exploreVisitCounter++;
    _load(forceRefresh: false);
  }

  Future<void> _load({required bool forceRefresh}) async {
    if (forceRefresh) {
      setState(() => _visitSeed = _exploreVisitCounter++);
    }
    if (_moodGroups.isEmpty && _charts == null && _releases.isEmpty) {
      setState(() => _loading = true);
    }

    final useTest = widget.moodsLoader != null ||
        widget.chartsLoader != null ||
        widget.releasesLoader != null;

    final moodsF = widget.moodsLoader != null
        ? widget.moodsLoader!(forceRefresh: forceRefresh)
        : (useTest
            ? Future.value(const ExploreCacheResult<List<ExploreMoodGroup>>(
                data: [], fromCache: false, isStale: false))
            : ExploreService.loadMoodGroups(
                forceRefresh: forceRefresh,
                disableCache: widget.disableCache,
              ));

    final chartsF = widget.chartsLoader != null
        ? widget.chartsLoader!(forceRefresh: forceRefresh)
        : (useTest
            ? Future.value(const ExploreCacheResult<ExploreChartsData>(
                data: ExploreChartsData(
                  regionCode: 'ZZ',
                  regionLabel: 'Global',
                  songs: [],
                  videos: [],
                  artists: [],
                ),
                fromCache: false,
                isStale: false,
              ))
            : ExploreService.loadCharts(
                forceRefresh: forceRefresh,
                disableCache: widget.disableCache,
              ));

    final releasesF = widget.releasesLoader != null
        ? widget.releasesLoader!(forceRefresh: forceRefresh)
        : (useTest
            ? Future.value(const ExploreCacheResult<List<ExploreReleaseItem>>(
                data: [], fromCache: false, isStale: false))
            : ExploreService.loadNewReleases(
                forceRefresh: forceRefresh,
                disableCache: widget.disableCache,
              ));

    try {
      final results = await Future.wait([moodsF, chartsF, releasesF]);
      if (!mounted) return;

      final moodsRes = results[0] as ExploreCacheResult<List<ExploreMoodGroup>>;
      final chartsRes = results[1] as ExploreCacheResult<ExploreChartsData>;
      final relRes = results[2] as ExploreCacheResult<List<ExploreReleaseItem>>;

      setState(() {
        _moodGroups = moodsRes.data;
        _charts = chartsRes.data.isEmpty ? null : chartsRes.data;
        _releases = relRes.data;
        _showingSaved = moodsRes.showingSavedFallback ||
            chartsRes.showingSavedFallback ||
            relRes.showingSavedFallback;

        // Ensure active chart tab actually has items.
        final c = _charts;
        if (c != null) {
          if (_chartTab == _ChartTab.songs && c.songs.isEmpty) {
            _chartTab =
                c.videos.isNotEmpty ? _ChartTab.videos : _ChartTab.artists;
          } else if (_chartTab == _ChartTab.videos && c.videos.isEmpty) {
            _chartTab =
                c.songs.isNotEmpty ? _ChartTab.songs : _ChartTab.artists;
          } else if (_chartTab == _ChartTab.artists && c.artists.isEmpty) {
            _chartTab =
                c.songs.isNotEmpty ? _ChartTab.songs : _ChartTab.videos;
          }
        }
      });
    } catch (_) {
      // Clear loading state even if a loader throws unexpectedly.
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  void _openMood(ExploreMoodCategory cat) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MoodPlaylistsScreen(category: cat)),
    );
  }

  void _openRelease(ExploreReleaseItem rel) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AlbumDetailScreen(
          album: Album(
            browseId: rel.browseId,
            title: rel.title,
            artist: rel.artist,
            year: rel.date,
            thumbnail: rel.thumbnail,
          ),
        ),
      ),
    );
  }

  void _playTrack(ExploreChartTrack t) {
    if (Get.isRegistered<PlayerController>()) {
      Get.find<PlayerController>().playVideoId(
        t.videoId,
        title: t.title,
        artist: t.artist,
        thumbnail: t.thumbnail,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final viewPad = MediaQuery.viewPaddingOf(context);
    final hasAny =
        _moodGroups.isNotEmpty || _charts != null || _releases.isNotEmpty;

    final visibleReleases = ExploreService.rotateSubset(
      _releases,
      count: 10,
      seed: _visitSeed,
    );
    final allMoods = <ExploreMoodCategory>[
      for (final g in _moodGroups) ...g.items,
    ];
    final topMoods = allMoods.take(6).toList();

    return Scaffold(
      backgroundColor: cs.surface,
      body: Column(
        children: [
          // ── Elevated Explore header matching Home / Library / Search ──
          Container(
            color: cs.surfaceContainerLow,
            padding: EdgeInsets.only(top: viewPad.top),
            child: SizedBox(
              height: 72,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, right: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (Navigator.canPop(context)) ...[
                      IconButton.filledTonal(
                        tooltip: 'Back',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          backgroundColor: Colors.black.withValues(alpha: 0.72),
                          foregroundColor: Colors.white,
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 22),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        'Explore',
                        style: theme.textTheme.headlineLarge?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    const HeaderHistoryButton(),
                    const SizedBox(width: 2),
                    const AccountAvatarButton(),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: cs.primary,
              backgroundColor: cs.surfaceContainer,
              onRefresh: () => _load(forceRefresh: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + viewPad.bottom),
                children: [
                  if (_showingSaved) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off_rounded,
                              size: 16, color: cs.onSurfaceVariant),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Showing saved results',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_loading)
                    _buildShimmer()
                  else if (!hasAny)
                    _buildEmptyError(theme, cs)
                  else ...[
                    // ── Compact 2×3 Moods & genres pill grid ─────────────
                    if (topMoods.isNotEmpty) ...[
                      Row(
                        children: [
                          Text(
                            'Moods & genres',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          if (allMoods.length > 6)
                            TextButton(
                              onPressed: () => _showAllMoodsSheet(context),
                              child: Text(
                                'See all',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _MoodGroupGrid(
                        items: topMoods,
                        onTap: _openMood,
                      ),
                      const SizedBox(height: 26),
                    ],

                    // ── New releases ───────────────────────────────────────
                    if (visibleReleases.isNotEmpty) ...[
                      Row(
                        children: [
                          Text(
                            'New releases',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => _AllReleasesScreen(
                                  releases: _releases,
                                  onOpen: _openRelease,
                                ),
                              ),
                            ),
                            child: Text(
                              'See all',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 222,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          itemCount: visibleReleases.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 14),
                          itemBuilder: (_, i) {
                            final rel = visibleReleases[i];
                            return _ReleaseCard(
                              release: rel,
                              onTap: () => _openRelease(rel),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 26),
                    ],

                // ── Trending now (regional charts) ─────────────────────────
                if (_charts != null) _buildChartsSection(theme, cs, _charts!),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartsSection(
    ThemeData theme,
    ColorScheme cs,
    ExploreChartsData charts,
  ) {
    final regionText = charts.regionCode == 'ZZ'
        ? 'Trending globally'
        : 'Trending in ${charts.regionLabel}';

    final hasSongs = charts.songs.isNotEmpty;
    final hasVideos = charts.videos.isNotEmpty;
    final hasArtists = charts.artists.isNotEmpty;
    final tabCount =
        (hasSongs ? 1 : 0) + (hasVideos ? 1 : 0) + (hasArtists ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Trending now',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              regionText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (tabCount > 1) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (hasSongs)
                  _ChartTabChip(
                    label: 'Songs',
                    selected: _chartTab == _ChartTab.songs,
                    onTap: () => setState(() => _chartTab = _ChartTab.songs),
                  ),
                if (hasSongs && (hasVideos || hasArtists))
                  const SizedBox(width: 8),
                if (hasVideos)
                  _ChartTabChip(
                    label: 'Videos',
                    selected: _chartTab == _ChartTab.videos,
                    onTap: () => setState(() => _chartTab = _ChartTab.videos),
                  ),
                if (hasVideos && hasArtists) const SizedBox(width: 8),
                if (hasArtists)
                  _ChartTabChip(
                    label: 'Artists',
                    selected: _chartTab == _ChartTab.artists,
                    onTap: () => setState(() => _chartTab = _ChartTab.artists),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_chartTab == _ChartTab.songs)
          ..._buildTrackRows(
            ExploreService.rotateSubset(charts.songs, count: 10, seed: _visitSeed),
          )
        else if (_chartTab == _ChartTab.videos)
          ..._buildTrackRows(
            ExploreService.rotateSubset(charts.videos, count: 10, seed: _visitSeed),
          )
        else
          ...List.generate(
            charts.artists.take(10).length,
            (i) => _TrendingArtistRow(
              rank: i + 1,
              artist: charts.artists[i],
            ),
          ),
      ],
    );
  }

  List<Widget> _buildTrackRows(List<ExploreChartTrack> tracks) {
    return List.generate(
      tracks.length,
      (i) => _TrendingTrackRow(
        rank: i + 1,
        track: tracks[i],
        onTap: () => _playTrack(tracks[i]),
      ),
    );
  }

  Widget _buildShimmer() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ShimmerBox(width: 160, height: 22, borderRadius: 8),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 2.7,
          ),
          itemCount: 6,
          itemBuilder: (_, __) => const ShimmerBox(
            width: double.infinity,
            height: 56,
            borderRadius: 16,
          ),
        ),
        const SizedBox(height: 28),
        const ShimmerBox(width: 140, height: 22, borderRadius: 8),
        const SizedBox(height: 12),
        const Row(
          children: [
            ShimmerBox(width: 156, height: 156, borderRadius: 20),
            SizedBox(width: 14),
            ShimmerBox(width: 156, height: 156, borderRadius: 20),
          ],
        ),
      ],
    );
  }

  void _showAllMoodsSheet(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 24),
          children: [
            for (final group in _moodGroups) ...[
              Text(
                group.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              _MoodGroupGrid(
                items: group.items,
                onTap: (cat) {
                  Navigator.pop(sheetCtx);
                  _openMood(cat);
                },
              ),
              const SizedBox(height: 22),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyError(ThemeData theme, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 80),
      child: Column(
        children: [
          Icon(Icons.explore_off_rounded,
              size: 52, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            'Could not load Explore right now',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Check your internet connection and pull to retry.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () => _load(forceRefresh: true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _AllReleasesScreen extends StatelessWidget {
  const _AllReleasesScreen({required this.releases, required this.onOpen});

  final List<ExploreReleaseItem> releases;
  final void Function(ExploreReleaseItem) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'New releases',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ),
      body: GridView.builder(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + bottomInset),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 20,
          childAspectRatio: 0.72,
        ),
        itemCount: releases.length,
        itemBuilder: (_, i) => _ReleaseCard(
          release: releases[i],
          onTap: () => onOpen(releases[i]),
        ),
      ),
    );
  }
}

class _MoodGroupGrid extends StatelessWidget {
  const _MoodGroupGrid({required this.items, required this.onTap});

  final List<ExploreMoodCategory> items;
  final void Function(ExploreMoodCategory) onTap;

  static IconData _iconFor(String raw, int idx) {
    final l = raw.toLowerCase();
    if (l.contains('chill') || l.contains('ambient') || l.contains('relax')) {
      return Icons.graphic_eq_rounded;
    }
    if (l.contains('night') || l.contains('sleep')) {
      return Icons.nightlight_round;
    }
    if (l.contains('focus') || l.contains('study') || l.contains('commute')) {
      return Icons.headphones_rounded;
    }
    if (l.contains('class') || l.contains('piano')) return Icons.piano_rounded;
    if (l.contains('energ') || l.contains('electr') || l.contains('workout')) {
      return Icons.bolt_rounded;
    }
    if (l.contains('romanc') || l.contains('love')) {
      return Icons.favorite_rounded;
    }
    if (l.contains('gam')) return Icons.sports_esports_rounded;
    if (l.contains('party')) return Icons.celebration_rounded;
    const fallbacks = [
      Icons.graphic_eq_rounded,
      Icons.nightlight_round,
      Icons.headphones_rounded,
      Icons.piano_rounded,
      Icons.music_note_rounded,
      Icons.bolt_rounded,
    ];
    return fallbacks[idx % fallbacks.length];
  }

  static (Color bg, Color iconFg) _styleFor(int i, ColorScheme cs) {
    switch (i % 6) {
      case 0:
        return (const Color(0xFF233B5D), const Color(0xFFAAC7FF));
      case 1:
        return (const Color(0xFF4A334B), const Color(0xFFDDBCE0));
      case 5:
        return (const Color(0xFF3A4252), const Color(0xFFBEC6DC));
      default:
        return (cs.surfaceContainer, cs.primary);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return GridView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.75,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final cat = items[i];
        final (bg, iconFg) = _styleFor(i, cs);
        return Semantics(
          button: true,
          label: cat.title,
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.22),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(cat),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(_iconFor(cat.title, i), size: 20, color: iconFg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        cat.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChartTabChip extends StatelessWidget {
  const _ChartTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: selected ? cs.primary : cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: selected ? cs.onPrimary : cs.onSurface,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.release, required this.onTap});

  final ExploreReleaseItem release;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sub = [
      if (release.type.isNotEmpty) release.type,
      if (release.date.isNotEmpty) release.date,
      if (release.artist.isNotEmpty) release.artist,
    ].join(' · ');

    return SizedBox(
      width: 158,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: release.thumbnail.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: release.thumbnail,
                      width: 158,
                      height: 158,
                      memCacheWidth: 400,
                      memCacheHeight: 400,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _placeholder(cs),
                    )
                  : _placeholder(cs),
            ),
            const SizedBox(height: 10),
            Text(
              release.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs) => Container(
        width: 158,
        height: 158,
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.album_rounded, size: 40, color: cs.onSurfaceVariant),
      );
}

class _TrendingTrackRow extends StatelessWidget {
  const _TrendingTrackRow({
    required this.rank,
    required this.track,
    required this.onTap,
  });

  final int rank;
  final ExploreChartTrack track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '$rank',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: rank == 1 ? cs.primary : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: track.thumbnail.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: track.thumbnail,
                          width: 52,
                          height: 52,
                          memCacheWidth: 150,
                          memCacheHeight: 150,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _placeholder(cs),
                        )
                      : _placeholder(cs),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (track.artist.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.play_arrow_rounded,
                    color: cs.onSurfaceVariant, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs) => Container(
        width: 52,
        height: 52,
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.music_note_rounded,
            size: 22, color: cs.onSurfaceVariant),
      );
}

class _TrendingArtistRow extends StatelessWidget {
  const _TrendingArtistRow({
    required this.rank,
    required this.artist,
  });

  final int rank;
  final ExploreChartArtist artist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ArtistScreen(
              name: artist.name,
              heroImageUrl:
                  artist.thumbnail.isNotEmpty ? artist.thumbnail : null,
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '$rank',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: rank == 1 ? cs.primary : cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            ClipOval(
              child: artist.thumbnail.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: artist.thumbnail,
                      width: 52,
                      height: 52,
                      memCacheWidth: 150,
                      memCacheHeight: 150,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _placeholder(cs),
                    )
                  : _placeholder(cs),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (artist.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      artist.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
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
    );
  }

  Widget _placeholder(ColorScheme cs) => Container(
        width: 52,
        height: 52,
        color: cs.primaryContainer,
        alignment: Alignment.center,
        child: Text(
          artist.name.isNotEmpty ? artist.name[0].toUpperCase() : '?',
          style: TextStyle(
            color: cs.onPrimaryContainer,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      );
}
