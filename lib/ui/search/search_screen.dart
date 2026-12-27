// ui/search/search_screen.dart
//
// Search backed by the real SearchService (/autocomplete). Recent searches
// come from PlayerController.searchHistory. Genre cards are not a fake API â€”
// each one simply runs a real autocomplete query for that term. Tapping a
// result plays it via playWithRecommendations and records it in history.

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/album_service.dart';
import '../../services/search_service.dart';
import '../../services/thumb_util.dart';
import '../app_theme.dart';
import '../artist/artist_screen.dart';
import '../shell/responsive.dart';
import '../ui_helpers.dart';
import '../widgets/account_sheet.dart';
import '../widgets/common_widgets.dart';
import '../widgets/track_actions.dart';
import 'album_detail_screen.dart';

// â”€â”€ Controller â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

enum SearchFilter { all, songs, artists, albums }

class SearchUiController extends GetxController {
  final query = ''.obs;
  final results = <SearchResult>[].obs;
  final albums = <Album>[].obs;
  final loading = false.obs;
  final filter = SearchFilter.all.obs;
  Timer? _debounce;

  /// Owned here rather than built in SearchScreen.build() â€” a controller
  /// constructed during build is recreated on every rebuild, which drops the
  /// typed text. The FocusNode also lets Ctrl+F (global shortcuts) put the
  /// caret in this field from outside the widget tree.
  final textController = TextEditingController();
  final searchFocus = FocusNode();

  void onChanged(String value) {
    query.value = value;
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      results.clear();
      albums.clear();
      loading.value = false;
      return;
    }
    loading.value = true;
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(value));
  }

  /// Runs a query immediately (used by genre cards). Mirrors the term into the
  /// field so the search box reflects what's actually being shown.
  void runQuery(String value) {
    query.value = value;
    textController.text = value;
    _debounce?.cancel();
    loading.value = true;
    _run(value);
  }

  Future<void> _run(String value) async {
    try {
      // Songs and albums resolve independently — fetch both at once so the album
      // strip and the track list land together rather than serially.
      final res = await Future.wait([
        SearchService.autocomplete(value),
        AlbumService.search(value),
      ]);
      if (query.value.trim() != value.trim()) return; // superseded
      results.assignAll(res[0] as List<SearchResult>);
      albums.assignAll(res[1] as List<Album>);
    } catch (_) {
      // Swallow transient network errors so loading never hangs.
    } finally {
      if (query.value.trim() == value.trim()) {
        loading.value = false;
      }
    }
  }

  @override
  void onClose() {
    _debounce?.cancel();
    textController.dispose();
    searchFocus.dispose();
    super.onClose();
  }
}

// â”€â”€ Screen â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sc = Get.put(SearchUiController());
    final pc = Get.find<PlayerController>();

    void play(SearchResult r) {
      AppHaptics.light();
      pc.addToSearchHistory(r.toLibraryTrack());
      pc.playWithRecommendations(
        r.videoId,
        title: r.title,
        artist: r.artistLine,
        thumbnail: r.thumbnail,
        duration: r.durationValue,
      );
    }

    void openAlbum(Album a) {
      AppHaptics.light();
      Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: a)));
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final topInset = MediaQuery.viewPaddingOf(context).top;
    return Column(
      children: [
        // â”€â”€ Elevated Search header matching Home / Library â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        Container(
          color: cs.surfaceContainerLow,
          padding: EdgeInsets.only(top: topInset),
          child: SizedBox(
            height: 72,
            child: Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.screenMargin,
                right: AppSpacing.screenMargin - 4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'Search',
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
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
        const SizedBox(height: 14),
        // â”€â”€ M3 SearchBar pill â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: AppSpacing.screenMargin),
          child: SearchBar(
            controller: sc.textController,
            focusNode: sc.searchFocus,
            onChanged: sc.onChanged,
            hintText: 'Songs, artists, or lyrics',
            hintStyle: WidgetStatePropertyAll(
              theme.textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
            ),
            textStyle: WidgetStatePropertyAll(
              theme.textTheme.bodyLarge?.copyWith(color: cs.onSurface),
            ),
            leading: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
            constraints: const BoxConstraints(minHeight: 50, maxHeight: 52),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16),
            ),
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
            trailing: [
              Obx(() => sc.query.value.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: Icon(Icons.close_rounded,
                          color: cs.onSurfaceVariant),
                      onPressed: () {
                        sc.textController.clear();
                        sc.onChanged('');
                      },
                    )),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // â”€â”€ Filter chips row â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        SizedBox(
          height: 38,
          child: Obx(() {
            final current = sc.filter.value;
            const options = [
              (SearchFilter.all, 'All'),
              (SearchFilter.songs, 'Songs'),
              (SearchFilter.artists, 'Artists'),
              (SearchFilter.albums, 'Albums'),
            ];
            return ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenMargin,
              ),
              itemCount: options.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final (value, label) = options[i];
                final active = current == value;
                return Material(
                  color: active ? cs.secondary : cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      AppHaptics.selection();
                      sc.filter.value = value;
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Center(
                        child: Text(
                          label,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: active ? cs.onSecondary : cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          }),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Obx(() {
            // Results view when a query is active.
            if (sc.query.value.trim().isNotEmpty) {
              final songs = sc.results;
              final albums = sc.albums;
              final activeFilter = sc.filter.value;
              if (sc.loading.value && songs.isEmpty && albums.isEmpty) {
                return Center(
                    child: EmberLoadingIndicator(
                        size: 48, contained: true, color: cs.primary));
              }

              if (activeFilter == SearchFilter.artists) {
                final seen = <String>{};
                final artists = <(String, String)>[];
                for (final r in songs) {
                  final primary =
                      prettyTitle(r.artistLine).split(',').first.trim();
                  if (primary.isNotEmpty && seen.add(primary.toLowerCase())) {
                    artists.add((primary, r.thumbnail));
                  }
                }
                if (artists.isEmpty) {
                  return const EmptyState(
                    icon: Icons.person_search_rounded,
                    title: 'No artists found',
                    message: 'Try a different artist name.',
                  );
                }
                return ListView.builder(
                  padding: EdgeInsets.only(bottom: bottomDockInset(context)),
                  itemCount: artists.length,
                  itemBuilder: (_, i) {
                    final (name, thumb) = artists[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.screenMargin,
                        vertical: 4,
                      ),
                      leading: ClipOval(
                        child: thumb.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: sizedThumb(thumb, ThumbnailSize.tile),
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 48,
                                height: 48,
                                color: cs.primaryContainer,
                                child: Icon(
                                  Icons.person_rounded,
                                  color: cs.onPrimaryContainer,
                                ),
                              ),
                      ),
                      title: Text(
                        name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Artist',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtistScreen(
                            name: name,
                            heroImageUrl: thumb.isNotEmpty ? thumb : null,
                          ),
                        ),
                      ),
                    );
                  },
                );
              }

              if (activeFilter == SearchFilter.albums) {
                if (albums.isEmpty) {
                  return const EmptyState(
                    icon: Icons.album_outlined,
                    title: 'No albums found',
                    message: 'Try a different album or artist.',
                  );
                }
                return ListView.builder(
                  padding: EdgeInsets.only(bottom: bottomDockInset(context)),
                  itemCount: albums.length,
                  itemBuilder: (_, i) {
                    final a = albums[i];
                    return TrackTile(
                      imageUrl: sizedThumb(a.thumbnail, ThumbnailSize.tile),
                      title: a.title,
                      subtitle: a.subtitle.isNotEmpty ? a.subtitle : 'Album',
                      onTap: () => openAlbum(a),
                    );
                  },
                );
              }

              if (songs.isEmpty && albums.isEmpty) {
                return const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No results',
                  message: 'Try a different song or artist.',
                );
              }
              final showAlbums =
                  activeFilter == SearchFilter.all && albums.isNotEmpty;
              return ListView.builder(
                padding: EdgeInsets.only(bottom: bottomDockInset(context)),
                itemCount: songs.length + (showAlbums ? 1 : 0),
                itemBuilder: (_, i) {
                  if (showAlbums && i == 0) {
                    return _AlbumStrip(albums: albums, onOpen: openAlbum);
                  }
                  final r = songs[i - (showAlbums ? 1 : 0)];
                  return SwipeToQueue(
                    slot: i,
                    videoId: r.videoId,
                    title: r.title,
                    artist: r.artistLine,
                    thumbnail: r.thumbnail,
                    duration: r.durationValue,
                    child: TrackTile(
                      imageUrl: sizedThumb(r.thumbnail, ThumbnailSize.tile),
                      title: r.title,
                      subtitle: r.artistLine,
                      trailingText: r.duration,
                      onTap: () => play(r),
                      onLongPress: () => showTrackActionsSheet(
                        context,
                        videoId: r.videoId,
                        title: r.title,
                        artist: r.artistLine,
                        thumbnail: r.thumbnail,
                        duration: r.durationValue,
                      ),
                    ),
                  );
                },
              );
            }
            // Idle view: recent searches + browse categories.
            return _IdleView(sc: sc, onPlay: play);
          }),
        ),
      ],
    );
  }
}

// â”€â”€ Albums strip (horizontal cards above the song results) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _AlbumStrip extends StatelessWidget {
  final List<Album> albums;
  final void Function(Album) onOpen;
  const _AlbumStrip({required this.albums, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Albums'),
        SizedBox(
          height: 208,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenMargin),
            itemCount: albums.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: AppSpacing.gutter),
            itemBuilder: (_, i) =>
                _AlbumCard(album: albums[i], onTap: () => onOpen(albums[i])),
          ),
        ),
        const SizedBox(height: AppSpacing.stackMd),
      ],
    );
  }
}

class _AlbumCard extends StatelessWidget {
  final Album album;
  final VoidCallback onTap;
  const _AlbumCard({required this.album, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 148,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtImage(
                url: sizedThumb(album.thumbnail, ThumbnailSize.card),
                size: 148,
                radius: AppRadius.sm),
            const SizedBox(height: 10),
            Text(prettyTitle(album.title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                    )),
            if (album.subtitle.isNotEmpty)
              Text(prettyTitle(album.subtitle),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      )),
          ],
        ),
      ),
    );
  }
}

class _IdleView extends StatelessWidget {
  final SearchUiController sc;
  final void Function(SearchResult) onPlay;
  const _IdleView({required this.sc, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    final pc = Get.find<PlayerController>();
    return ListView(
      padding: EdgeInsets.only(bottom: bottomDockInset(context)),
      children: [
        Obx(() {
          final recent = pc.searchHistory;
          if (recent.isEmpty) {
            return const Padding(
              padding: EdgeInsets.only(top: 56),
              child: EmptyState(
                icon: Icons.search_rounded,
                title: 'Search music',
                message: 'Find songs, artists, albums, or lyrics.',
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.screenMargin, 0,
                    AppSpacing.screenMargin, 8),
                child: Row(
                  children: [
                    Expanded(
                        child: Text('Recent',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700))),
                    TextButton(
                      onPressed: pc.clearSearchHistory,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.secondary,
                      ),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ),
              ...recent.take(10).map((t) => TrackTile(
                    imageUrl: sizedThumb(t.thumbnail, ThumbnailSize.tile),
                    title: t.title,
                    subtitle: 'Song \u00B7 ${t.artist}',
                    trailing: Tooltip(
                      message: 'Recent track',
                      child: Icon(Icons.north_west_rounded,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          size: 18),
                    ),
                    onTap: () => pc.playWithRecommendations(
                      t.videoId,
                      title: t.title,
                      artist: t.artist,
                      thumbnail: t.thumbnail,
                      duration: t.durationValue,
                    ),
                  )),
            ],
          );
        }),
      ],
    );
  }
}

