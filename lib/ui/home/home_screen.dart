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
  Worker? _authWorker;

  /// Curated / personalized mixes (local fallback).
  final mixes = <Mix>[].obs;
  final loadingMixes = false.obs;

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
    feedError.value = false;
    loadHomeFeed(forceRefresh: true);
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
        feedError.value = false;
        await HomeFeedCache.save(
          YtAuthService.instance.accountFingerprint,
          res,
        );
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
      if (res == null || res.shelves.isEmpty) {
        _hasMoreFeed = false;
        _continuation = null;
        return;
      }
      final existingTitles = ytShelves.map((s) => s.title).toSet();
      final added = res.shelves
          .where((s) => !existingTitles.contains(s.title))
          .toList();
      if (added.isNotEmpty) {
        ytShelves.addAll(added);
      }
      _continuation = res.continuation;
      _hasMoreFeed = res.continuation != null && added.isNotEmpty;
      await HomeFeedCache.save(
        YtAuthService.instance.accountFingerprint,
        YtHomeFeedResult(
          shelves: ytShelves.toList(),
          continuation: _continuation,
        ),
      );
    } catch (_) {
      // Keep loaded shelves on continuation failure.
      _hasMoreFeed = false;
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final home = Get.put(HomeController());
    final pc = Get.find<PlayerController>();

    return RefreshIndicator(
      color: cs.primary,
      backgroundColor: cs.surfaceContainerHigh,
      onRefresh: () => Future.wait([
        home.loadHomeFeed(forceRefresh: true),
        home.loadMixes(forceRefresh: true),
      ]),
      child: ValueListenableBuilder(
        valueListenable: Hive.box('ListeningHistory').listenable(),
        builder: (context, _, __) => ValueListenableBuilder(
          valueListenable: Hive.box('LibraryBox').listenable(),
          builder: (context, ___, ____) => _buildScroll(context, home, pc),
        ),
      ),
    );
  }

  Widget _buildScroll(
      BuildContext context, HomeController home, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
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

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical &&
            n.metrics.pixels >= n.metrics.maxScrollExtent - 400) {
          home.loadMoreFeed();
        }
        return false;
      },
      child: CustomScrollView(
        slivers: [
        // ── Header: "ember" + round Settings button ─────────────────────
        SliverAppBar(
          pinned: true,
          toolbarHeight: 72,
          backgroundColor: cs.surfaceContainerLow,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          titleSpacing: AppSpacing.screenMargin,
          title: Text(
            'Home',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
              letterSpacing: -0.5,
            ),
          ),
          actions: const [
            HeaderHistoryButton(),
            SizedBox(width: 2),
            Padding(
              padding: EdgeInsets.only(right: AppSpacing.screenMargin - 4),
              child: AccountAvatarButton(),
            ),
          ],
        ),

        // ── Speed dial (replaces Top Picks for You) ─────────────────────
        Obx(() {
          final entries = buildSpeedDialEntries(home.ytShelves);
          if (entries.isEmpty && home.loadingFeed.value) {
            return const SliverToBoxAdapter(child: _TopPicksSkeleton());
          }
          if (entries.isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }
          return SliverToBoxAdapter(child: SpeedDialSection(entries: entries));
        }),

        // ── YouTube Music Home Feed (or loading / local fallback) ────────
        Obx(() {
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

