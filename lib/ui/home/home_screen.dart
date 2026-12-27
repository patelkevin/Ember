// ui/home/home_screen.dart
//
// Home screen backed by real on-device data only:
//   • Header             → "ember" + round Settings button
//   • Top Picks for You  → tall horizontal-scroll cards (PersonalizedMixes / Mixes)
//   • Recents            → 4-row horizontal columns (ListeningHistoryService)
//   • Your Top Songs     → 4-row horizontal columns (home_shelves.topSongs)
//   • Mixed for you      → square cards (remaining mixes)
//   • From your library  → square cards (LibraryService.getPlaylists)
//   • Rediscover         → square cards (home_shelves.rediscover)

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../controllers/player_controller.dart';
import '../../services/album_service.dart';
import '../../services/home_feed_cache.dart';
import '../../services/home_shelves.dart';
import '../../services/library_service.dart';
import '../../services/listening_history_service.dart';
import '../../services/mixes_service.dart';
import '../../services/personalized_mixes_service.dart';
import '../../services/recommendation_service.dart';
import '../../services/thumb_util.dart';
import '../../services/yt_auth_service.dart';
import '../../services/yt_music_service.dart';
import '../app_theme.dart';
import '../theme/motion.dart';
import '../library/library_screen.dart';
import '../widgets/offline_banner.dart';
import '../widgets/shimmer_placeholder.dart';
import '../search/album_detail_screen.dart';
import '../shell/responsive.dart';
import '../ui_helpers.dart';
import '../widgets/account_sheet.dart';
import 'speed_dial_section.dart';
import '../widgets/common_widgets.dart';
import '../widgets/track_actions.dart';
import 'mix_detail_screen.dart';
import 'yt_playlist_detail_screen.dart';

part 'home_top_picks.dart';
part 'home_shelves.dart';


// ── Controller ───────────────────────────────────────────────────────────────

String greetingForTime(DateTime now) {
  final hour = now.hour;
  if (hour >= 5 && hour < 12) return 'Good morning';
  if (hour >= 12 && hour < 17) return 'Good afternoon';
  if (hour >= 17 && hour < 21) return 'Good evening';
  return 'Good night';
}

const List<String> _homeMoods = [
  'Energize',
  'Relax',
  'Feel good',
  'Party',
  'Romance',
  'Focus',
  'Workout',
];

class HomeController extends GetxController with WidgetsBindingObserver {
  /// Time-of-day greeting shown in the Home header, refreshed on resume.
  final greeting = greetingForTime(DateTime.now()).obs;

  /// YouTube Music home feed shelves (`FEmusic_home`).
  final ytShelves = <YtHomeShelf>[].obs;
  final loadingFeed = false.obs;
  final loadingMoreFeed = false.obs;
  final feedError = false.obs;
  String? _continuation;
  bool _hasMoreFeed = false;
  int _emptyContinuationPages = 0;
  Worker? _authWorker;

  /// Curated / personalized mixes (local fallback).
  final mixes = <Mix>[].obs;
  final loadingMixes = false.obs;

  /// In-place mood chip filter for Home (never redirects to Search).
  final selectedMood = RxnString();
  final moodLoading = false.obs;
  final moodError = false.obs;
  final moodSongs = <RecommendedTrack>[].obs;
  final moodAlbums = <Album>[].obs;
  final _moodCache =
      <String, ({List<RecommendedTrack> songs, List<Album> albums})>{};

  Future<void> selectMood(String mood) async {
    if (selectedMood.value == mood) {
      selectedMood.value = null;
      moodError.value = false;
      return;
    }
    selectedMood.value = mood;
    moodError.value = false;

    final cached = _moodCache[mood];
    if (cached != null) {
      moodSongs.assignAll(cached.songs);
      moodAlbums.assignAll(cached.albums);
      moodLoading.value = false;
      return;
    }

    await _fetchMood(mood);
  }

  Future<void> _fetchMood(String mood) async {
    moodLoading.value = true;
    moodError.value = false;
    try {
      final results = await Future.wait([
        YtMusicService.searchSongs('$mood music'),
        YtMusicService.searchAlbums('$mood music'),
      ]);
      if (selectedMood.value != mood) return;
      final songs = (results[0] as List<YtMusicSong>)
          .take(20)
          .map((s) => RecommendedTrack(
                videoId: s.videoId,
                title: s.title,
                artist: s.artists.join(', '),
                thumbnail: s.thumbnail,
                duration: s.duration,
              ))
          .toList();
      final albums = (results[1] as List<YtMusicAlbum>)
          .take(12)
          .map((a) => Album(
                browseId: a.browseId,
                title: a.title,
                artist: a.artist,
                year: a.year,
                thumbnail: a.thumbnail,
              ))
          .toList();
      _moodCache[mood] = (songs: songs, albums: albums);
      moodSongs.assignAll(songs);
      moodAlbums.assignAll(albums);
      moodError.value = songs.isEmpty && albums.isEmpty;
    } catch (_) {
      if (selectedMood.value != mood) return;
      moodError.value = true;
    } finally {
      if (selectedMood.value == mood) {
        moodLoading.value = false;
      }
    }
  }

  Future<void> refreshActiveMood() async {
    final mood = selectedMood.value;
    if (mood == null) return;
    _moodCache.remove(mood);
    await _fetchMood(mood);
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    refreshGreeting();
    _restoreCachedFeed();
    loadHomeFeed();
    loadMixes();
    _authWorker = ever<bool>(YtAuthService.instance.isSignedIn, (_) {
      _onAuthChanged();
    });
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _authWorker?.dispose();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshGreeting();
    }
  }

  void refreshGreeting() {
    greeting.value = greetingForTime(DateTime.now());
  }

  void _restoreCachedFeed() {
    final cached =
        HomeFeedCache.load(YtAuthService.instance.accountFingerprint);
    if (cached != null && cached.shelves.isNotEmpty) {
      ytShelves.assignAll(cached.shelves);
      _continuation = cached.continuation;
      _hasMoreFeed = cached.continuation != null;
    }
  }

  void _onAuthChanged() {
    ytShelves.clear();
    _continuation = null;
    _hasMoreFeed = false;
    _emptyContinuationPages = 0;
    feedError.value = false;
    loadHomeFeed(forceRefresh: true);
  }

  String _shelfKey(YtHomeShelf s) {
    final firstId = s.kind == YtHomeShelfKind.songs
        ? (s.songs.isNotEmpty ? s.songs.first.videoId : '')
        : (s.cards.isNotEmpty ? s.cards.first.id : '');
    return '${s.title}|$firstId';
  }

  Future<void> loadHomeFeed({bool forceRefresh = false}) async {
    if (loadingFeed.value && !forceRefresh) return;
    loadingFeed.value = true;
    feedError.value = false;
    try {
      final res = await YtMusicService.fetchHomeFeed();
      if (res != null && res.shelves.isNotEmpty) {
        ytShelves.assignAll(res.shelves);
        _continuation = res.continuation;
        _hasMoreFeed = res.continuation != null;
        _emptyContinuationPages = 0;
        feedError.value = false;
        await HomeFeedCache.save(
          YtAuthService.instance.accountFingerprint,
          res,
        );
        // Eagerly fetch the next page so Home feels deep immediately.
        if (_hasMoreFeed) {
          Future.microtask(loadMoreFeed);
        }
      } else {
        feedError.value = true;
      }
    } catch (_) {
      feedError.value = true;
    } finally {
      loadingFeed.value = false;
    }
  }

  Future<void> loadMoreFeed() async {
    if (loadingMoreFeed.value || !_hasMoreFeed || _continuation == null) {
      return;
    }
    loadingMoreFeed.value = true;
    try {
      final res = await YtMusicService.fetchHomeFeed(
        continuation: _continuation,
      );
      if (res == null) {
        // Keep _hasMoreFeed true on transient null unless no token exists.
        return;
      }
      final existingKeys = ytShelves.map(_shelfKey).toSet();
      final added = res.shelves
          .where((s) => !existingKeys.contains(_shelfKey(s)))
          .toList();
      if (added.isNotEmpty) {
        ytShelves.addAll(added);
        _emptyContinuationPages = 0;
      } else {
        _emptyContinuationPages++;
      }
      _continuation = res.continuation;
      _hasMoreFeed = res.continuation != null && _emptyContinuationPages < 2;
      await HomeFeedCache.save(
        YtAuthService.instance.accountFingerprint,
        YtHomeFeedResult(
          shelves: ytShelves.toList(),
          continuation: _continuation,
        ),
      );
    } catch (_) {
      // Stop only after repeated failures so transient drops can retry on scroll.
      _emptyContinuationPages++;
      if (_emptyContinuationPages >= 2) {
        _hasMoreFeed = false;
      }
    } finally {
      loadingMoreFeed.value = false;
    }
  }

  Future<void> loadMixes({bool forceRefresh = false}) async {
    loadingMixes.value = true;
    try {
      var loaded =
          await PersonalizedMixesService.getMixes(forceRefresh: forceRefresh);
      if (loaded.isEmpty) {
        loaded = await MixesService.getMixes(forceRefresh: forceRefresh);
      }
      mixes.assignAll(loaded);
    } finally {
      loadingMixes.value = false;
    }
  }
}

// ── Screen ───────────────────────────────────────────────────────────────────

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final home = Get.put(HomeController());
    final pc = Get.find<PlayerController>();

    return ValueListenableBuilder(
      valueListenable: Hive.box('ListeningHistory').listenable(),
      builder: (context, _, __) => ValueListenableBuilder(
        valueListenable: Hive.box('LibraryBox').listenable(),
        builder: (context, ___, ____) => _buildScroll(context, home, pc),
      ),
    );
  }

  Widget _buildScroll(
      BuildContext context, HomeController home, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final history = ListeningHistoryService.all();
    final liked = LibraryService.getLiked();

    final recentTracks = (history.toList()
          ..sort((a, b) => b.lastMs.compareTo(a.lastMs)))
        .take(16)
        .map((e) => RecommendedTrack(
              videoId: e.videoId,
              title: e.title,
              artist: e.artist,
              thumbnail: e.thumbnail,
              duration: e.duration,
            ))
        .toList();

    final mostPlayedTracks = (history.where((e) => e.count >= 2).toList()
          ..sort((a, b) {
            final byCount = b.count.compareTo(a.count);
            return byCount != 0 ? byCount : b.lastMs.compareTo(a.lastMs);
          }))
        .take(16)
        .map((e) => RecommendedTrack(
              videoId: e.videoId,
              title: e.title,
              artist: e.artist,
              thumbnail: e.thumbnail,
              duration: e.duration,
            ))
        .toList();

    final recentlyAddedTracks = liked
        .take(16)
        .map((t) => RecommendedTrack(
              videoId: t.videoId,
              title: t.title,
              artist: t.artist,
              thumbnail: t.thumbnail,
              duration: t.duration,
            ))
        .toList();

    final rediscoverTracks = rediscover(liked, history, DateTime.now());

    return Stack(
      children: [
        EmberRefreshIndicator(
          edgeOffset: topPad + 56,
          onRefresh: () {
            if (home.selectedMood.value != null) {
              return home.refreshActiveMood();
            }
            return Future.wait([
              home.loadHomeFeed(forceRefresh: true),
              home.loadMixes(forceRefresh: true),
            ]);
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (home.selectedMood.value == null &&
                  n.metrics.axis == Axis.vertical &&
                  n.metrics.pixels >= n.metrics.maxScrollExtent - 800) {
                home.loadMoreFeed();
              }
              return false;
            },
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // ── Floating / snapping Ember header ────────────────────
                SliverAppBar(
                  floating: true,
                  snap: true,
                  pinned: false,
                  primary: true,
                  automaticallyImplyLeading: false,
                  backgroundColor: cs.surfaceContainerLow,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  toolbarHeight: 58,
                  titleSpacing: AppSpacing.screenMargin,
                  title: Row(
                    children: [
                      const _EmberFestiveLogo(size: 32),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Ember',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  actions: const [
                    HeaderHistoryButton(),
                    SizedBox(width: 2),
                    Padding(
                      padding:
                          EdgeInsets.only(right: AppSpacing.screenMargin - 4),
                      child: AccountAvatarButton(),
                    ),
                  ],
                ),

                // ── Mood quick-filter chips (scroll with feed) ──────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.screenMargin,
                        ),
                        itemCount: _homeMoods.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final mood = _homeMoods[i];
                          return Obx(() {
                            final selected = home.selectedMood.value == mood;
                            return Material(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () {
                                  AppHaptics.selection();
                                  home.selectMood(mood);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  curve: AppMotion.emphasizedDecelerate,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  decoration: ShapeDecoration(
                                    color: selected
                                        ? cs.secondaryContainer
                                        : cs.surfaceContainerLow,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Center(
                                    child: AnimatedDefaultTextStyle(
                                      duration:
                                          const Duration(milliseconds: 180),
                                      style:
                                          theme.textTheme.labelLarge!.copyWith(
                                        color: selected
                                            ? cs.onSecondaryContainer
                                            : cs.onSurface,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                      child: Text(mood),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          });
                        },
                      ),
                    ),
                  ),
                ),

                // ── Active mood results (replaces Speed dial & feed) ─
                    Obx(() {
                      final mood = home.selectedMood.value;
                      if (mood == null) {
                        return const SliverToBoxAdapter(
                          child: SizedBox.shrink(),
                        );
                      }
                      if (home.moodLoading.value) {
                        return const SliverToBoxAdapter(
                          child: HomeFeedShimmer(),
                        );
                      }
                      if (home.moodError.value &&
                          home.moodSongs.isEmpty &&
                          home.moodAlbums.isEmpty) {
                        return SliverToBoxAdapter(
                          child: _FeedStatusBanner(
                            message: 'Could not load $mood picks',
                            onRetry: home.refreshActiveMood,
                          ),
                        );
                      }
                      return SliverList(
                        delegate: SliverChildListDelegate([
                          const SizedBox(height: 8),
                          if (home.moodSongs.isNotEmpty)
                            _SongColumnsShelf(
                              title: '$mood picks',
                              tracks: home.moodSongs.toList(),
                            ),
                          if (home.moodAlbums.isNotEmpty)
                            _Carousel(
                              title: '$mood albums',
                              cardSize: 148,
                              children: home.moodAlbums
                                  .map((a) => ArtCard(
                                        imageUrl: sizedThumb(
                                            a.thumbnail, ThumbnailSize.card),
                                        title: a.title,
                                        subtitle: a.artist,
                                        size: 148,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                AlbumDetailScreen(album: a),
                                          ),
                                        ),
                                      ))
                                  .toList(),
                            ),
                        ]),
                      );
                    }),

                    // ── Speed dial ───────────────────────────────────────
                    Obx(() {
                      if (home.selectedMood.value != null) {
                        return const SliverToBoxAdapter(
                          child: SizedBox.shrink(),
                        );
                      }
                      final entries = buildSpeedDialEntries(home.ytShelves);
                      if (entries.isEmpty && home.loadingFeed.value) {
                        return const SliverToBoxAdapter(
                          child: _TopPicksSkeleton(),
                        );
                      }
                      if (entries.isEmpty) {
                        return const SliverToBoxAdapter(
                          child: SizedBox.shrink(),
                        );
                      }
                      return SliverToBoxAdapter(
                        child: SpeedDialSection(entries: entries),
                      );
                    }),

                    // ── YouTube Music Home Feed (or local fallback) ──────
                    Obx(() {
                      if (home.selectedMood.value != null) {
                        return const SliverToBoxAdapter(
                          child: SizedBox.shrink(),
                        );
                      }
                      final shelves = home.ytShelves;
          final loading = home.loadingFeed.value;
          final hasError = home.feedError.value;

          if (shelves.isEmpty && loading) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }

          if (shelves.isNotEmpty) {
            return SliverList(
              delegate: SliverChildListDelegate([
                if (hasError)
                  _FeedStatusBanner(
                    message: 'Showing cached home feed',
                    onRetry: () => home.loadHomeFeed(forceRefresh: true),
                  ),
                for (final shelf in shelves)
                  if (shelf.kind == YtHomeShelfKind.songs)
                    _SongColumnsShelf(
                      title: shelf.title,
                      tracks: shelf.songs
                          .map((s) => RecommendedTrack(
                                videoId: s.videoId,
                                title: s.title,
                                artist: s.artists.join(', '),
                                thumbnail: s.thumbnail,
                                duration: s.duration,
                              ))
                          .toList(),
                    )
                  else
                    _Carousel(
                      title: shelf.title,
                      cardSize: 152,
                      children: shelf.cards
                          .map((c) => ArtCard(
                                imageUrl: sizedThumb(
                                    c.thumbnail, ThumbnailSize.card),
                                title: c.title,
                                subtitle: c.subtitle,
                                size: 152,
                                onTap: () => _openHomeCard(context, c),
                              ))
                          .toList(),
                    ),
                if (home.loadingMoreFeed.value)
                  const HomeFeedShimmer(),
              ]),
            );
          }

          // Feed failed / unavailable — fall back to local shelves.
          return SliverList(
            delegate: SliverChildListDelegate([
              if (hasError)
                OfflineBanner(
                  message:
                      'No internet — showing local library.',
                  actionLabel: 'Downloads',
                  onAction: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const DownloadsScreen(),
                    ),
                  ),
                ),
              if (recentTracks.isNotEmpty)
                _SongColumnsShelf(title: 'Recents', tracks: recentTracks),
              if (mostPlayedTracks.isNotEmpty)
                _SongColumnsShelf(
                    title: 'Most played', tracks: mostPlayedTracks),
              if (recentlyAddedTracks.isNotEmpty)
                _SongColumnsShelf(
                    title: 'Recently added', tracks: recentlyAddedTracks),
              _PlaylistsRow(),
              Builder(builder: (context) {
                final rest = home.mixes.length > 3
                    ? home.mixes.skip(3).toList()
                    : home.mixes.toList();
                if (rest.isEmpty) return const SizedBox.shrink();
                return _Carousel(
                  title: 'Mixed for you',
                  cardSize: 152,
                  children: rest
                      .map((m) => ArtCard(
                            imageUrl: m.image,
                            title: m.title,
                            subtitle: '${m.trackCount} songs',
                            size: 152,
                            onTap: () => _openMix(context, m),
                            onLongPress: () => _showMixActions(context, m),
                          ))
                      .toList(),
                );
              }),
              if (rediscoverTracks.length >= 4)
                _TrackShelf(
                  title: 'Rediscover',
                  subtitle: "Songs you loved but haven't played lately",
                  cardSize: 140,
                  tracks: rediscoverTracks,
                ),
              if (pc.searchHistory.isEmpty &&
                  home.mixes.isEmpty &&
                  !home.loadingMixes.value &&
                  LibraryService.getPlaylists().isEmpty &&
                  liked.isEmpty &&
                  history.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: EmptyState(
                    icon: Icons.graphic_eq_rounded,
                    title: 'Welcome to ember',
                    message:
                        'Search for a song to start listening — your home will\nfill up with picks made just for you.',
                  ),
                ),
            ]),
          );
        }),

                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: bottomDockInset(context) +
                            MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        // Solid status-bar scrim so scrolling cards never show behind clock
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topPad,
          child: ColoredBox(color: cs.surfaceContainerLow),
        ),
      ],
    );
  }
}

void _openHomeCard(BuildContext context, YtHomeCard card) {
  if (card.kind == YtHomeCardKind.album) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AlbumDetailScreen(
          album: Album(
            browseId: card.id,
            title: card.title,
            artist: card.subtitle,
            year: '',
            thumbnail: card.thumbnail,
          ),
        ),
      ),
    );
  } else {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => YtPlaylistDetailScreen(
          playlistId: card.id,
          title: card.title,
          thumbnail: card.thumbnail,
        ),
      ),
    );
  }
}

class _FeedStatusBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _FeedStatusBanner({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        8,
        AppSpacing.screenMargin,
        12,
      ),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded,
                  size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _openMix(BuildContext context, Mix mix) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => MixDetailScreen(mix: mix)));

/// Ember logo with a lightweight seasonal Santa hat & snowflakes overlay
/// (shown during December).
class _EmberFestiveLogo extends StatelessWidget {
  final double size;
  const _EmberFestiveLogo({this.size = 32});

  @override
  Widget build(BuildContext context) {
    final showFestive = DateTime.now().month == DateTime.december;
    final logo = Image.asset(
      'assets/app_icon_foreground.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
    if (!showFestive) return logo;
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size + 8,
      height: size + 6,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomLeft,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 1),
            child: logo,
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _FestiveOverlayPainter(
                flakeColor: cs.primary.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FestiveOverlayPainter extends CustomPainter {
  final Color flakeColor;
  const _FestiveOverlayPainter({required this.flakeColor});

  void _drawFlake(Canvas canvas, Offset c, double r, Paint paint) {
    for (var i = 0; i < 3; i++) {
      final angle = i * (3.1415926535 / 3);
      final dx = r * (i == 0 ? 1.0 : (i == 1 ? 0.5 : -0.5));
      final dy = r * (i == 0 ? 0.0 : 0.8660254);
      final _ = angle;
      canvas.drawLine(
        Offset(c.dx - dx, c.dy - dy),
        Offset(c.dx + dx, c.dy + dy),
        paint,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Tiny snowflakes around the logo.
    final flakePaint = Paint()
      ..color = flakeColor
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    _drawFlake(canvas, Offset(w * 0.06, h * 0.44), 2.5, flakePaint);
    _drawFlake(canvas, Offset(w * 0.90, h * 0.24), 2.8, flakePaint);
    _drawFlake(canvas, Offset(w * 0.95, h * 0.56), 2.0, flakePaint);

    // Santa hat perched on top of the Ember logo.
    final hatPath = Path()
      ..moveTo(w * 0.30, h * 0.32)
      ..quadraticBezierTo(w * 0.42, h * 0.02, w * 0.64, h * 0.14)
      ..lineTo(w * 0.72, h * 0.22)
      ..quadraticBezierTo(w * 0.56, h * 0.16, w * 0.58, h * 0.32)
      ..close();
    canvas.drawPath(
      hatPath,
      Paint()
        ..color = const Color(0xFFD93025)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    // Fluffy white brim.
    final brim = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.45, h * 0.32),
        width: w * 0.34,
        height: h * 0.11,
      ),
      const Radius.circular(99),
    );
    canvas.drawRRect(
      brim,
      Paint()
        ..color = const Color(0xFFF8F9FA)
        ..isAntiAlias = true,
    );

    // Pom-pom ball on tip of hat.
    canvas.drawCircle(
      Offset(w * 0.73, h * 0.22),
      h * 0.075,
      Paint()
        ..color = const Color(0xFFF8F9FA)
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _FestiveOverlayPainter oldDelegate) =>
      oldDelegate.flakeColor != flakeColor;
}

