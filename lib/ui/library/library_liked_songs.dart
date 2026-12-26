part of 'library_screen.dart';

// ── Liked Songs ────────────────────────────────────────────────────────────

/// Sort picker shared by Liked Songs and playlist detail, so the two can't
/// drift apart. Shows a radio mark against the active mode.
class PlaylistSortMenu extends StatelessWidget {
  final PlaylistSort current;
  final ValueChanged<PlaylistSort> onSelected;

  const PlaylistSortMenu(
      {super.key, required this.current, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PopupMenuButton<PlaylistSort>(
      icon: Icon(Icons.sort_rounded, color: cs.onSurface),
      tooltip: 'Sort',
      color: cs.surfaceContainerHigh,
      initialValue: current,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final mode in PlaylistSort.values)
          PopupMenuItem(
            value: mode,
            child: Row(
              children: [
                Icon(
                  mode == current
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color:
                      mode == current ? cs.primary : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Text(mode.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurface, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
      ],
    );
  }
}

class LikedSongsScreen extends StatefulWidget {
  const LikedSongsScreen({super.key});

  @override
  State<LikedSongsScreen> createState() => _LikedSongsScreenState();
}

class _LikedSongsScreenState extends State<LikedSongsScreen> {
  late PlaylistSort _sort =
      LibraryService.getPlaylistSort(LibraryService.likedSortKey);
  List<LibraryTrack>? _ytLiked;
  bool _loadingYt = false;

  @override
  void initState() {
    super.initState();
    if (YtAuthService.instance.isSignedIn.value) {
      _loadYtLiked();
    }
  }

  Future<void> _loadYtLiked() async {
    if (_loadingYt) return;
    setState(() => _loadingYt = true);
    final songs = await YtMusicService.fetchLikedSongs();
    if (!mounted) return;
    setState(() {
      _loadingYt = false;
      if (songs != null) {
        _ytLiked = songs
            .map((s) => LibraryTrack(
                  videoId: s.videoId,
                  title: s.title,
                  artist: s.artists.join(', '),
                  thumbnail: s.thumbnail,
                  duration: s.duration,
                ))
            .toList();
      }
    });
  }

  void _setSort(PlaylistSort next) {
    if (next == _sort) return;
    LibraryService.setPlaylistSort(LibraryService.likedSortKey, next);
    setState(() => _sort = next);
  }

  List<LibraryTrack> _mergedLiked(bool signedIn) {
    final local = LibraryService.getLiked();
    if (!signedIn || _ytLiked == null || _ytLiked!.isEmpty) return local;
    final seen = <String>{for (final t in local) t.videoId};
    return [
      ...local,
      for (final t in _ytLiked!)
        if (seen.add(t.videoId)) t,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pc = Get.find<PlayerController>();
    final signedIn = YtAuthService.instance.isSignedIn.value;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ValueListenableBuilder<int>(
      valueListenable: LibraryService.changes,
      builder: (context, _, __) {
        final liked = _mergedLiked(signedIn);
        // Liked songs are stored newest-first (like() inserts at 0), unlike
        // playlists which append — apply() needs telling so untimestamped
        // entries don't sort backwards.
        final visible = _sort.apply(liked, storedNewestFirst: true);

        return Scaffold(
      backgroundColor: cs.surface,
      body: ScreenWithMiniPlayer(
        reserveSpace: true,
        child: RefreshIndicator(
          color: cs.primary,
          backgroundColor: cs.surfaceContainerHigh,
          onRefresh: signedIn ? _loadYtLiked : () async {},
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                backgroundColor: cs.surface,
                pinned: true,
                leadingWidth: kAppBarLeadingWidth,
                leading: const AppBarBackButton(),
                title: Text('Liked songs',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                // Icon edges land on the screen margin, mirroring the back button.
                actionsPadding:
                    const EdgeInsets.only(right: AppSpacing.screenMargin - 12),
                actions: [
                  if (liked.isNotEmpty)
                    PlaylistSortMenu(current: _sort, onSelected: _setSort),
                ],
              ),
              if (signedIn && _loadingYt && liked.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: cs.primary),
                  ),
                )
              else if (liked.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'No liked songs',
                    message: signedIn
                        ? 'Your YouTube Music liked songs will appear here.'
                        : 'Tap the heart on any track to save it here.',
                  ),
                )
              else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.screenMargin, 8,
                      AppSpacing.screenMargin, AppSpacing.gutter),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play'),
                          onPressed: () => pc.playAllMedia(
                              visible.map((t) => t.toMediaItem()).toList()),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.gutter),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: cs.surfaceContainerHigh,
                            foregroundColor: cs.onSurface,
                          ),
                          icon: const Icon(Icons.shuffle_rounded),
                          label: const Text('Shuffle'),
                          onPressed: () => pc.playShuffledMedia(
                              visible.map((t) => t.toMediaItem()).toList()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_sort == PlaylistSort.custom)
                SliverReorderableList(
                  itemCount: visible.length,
                  onReorderItem: (oldIndex, newIndex) {
                    // onReorderItem provides post-removal newIndex; convert to
                    // LibraryService's pre-removal convention.
                    final rawNew = newIndex > oldIndex ? newIndex + 1 : newIndex;
                    LibraryService.reorderLiked(oldIndex, rawNew);
                    setState(() {});
                  },
                  itemBuilder: (context, i) => _likedRow(
                    context,
                    pc: pc,
                    tracks: visible,
                    index: i,
                    reorderable: true,
                    onUnlike: (id) {
                      _ytLiked?.removeWhere((t) => t.videoId == id);
                      if (pc.currentSong.value?.id == id) {
                        pc.isCurrentSongLiked.value =
                            LibraryService.isLiked(id);
                      }
                      setState(() {});
                    },
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _likedRow(
                      context,
                      pc: pc,
                      tracks: visible,
                      index: i,
                      reorderable: false,
                      onUnlike: (id) {
                        _ytLiked?.removeWhere((t) => t.videoId == id);
                        if (pc.currentSong.value?.id == id) {
                          pc.isCurrentSongLiked.value =
                              LibraryService.isLiked(id);
                        }
                        setState(() {});
                      },
                    ),
                    childCount: visible.length,
                  ),
                ),
            ],
          ],
        ),
        ),
      ),
    );
      },
    );
  }
}

/// A liked-songs row. Mirrors [_playlistRow] but unlikes instead of removing
/// from a playlist.
Widget _likedRow(
  BuildContext context, {
  required PlayerController pc,
  required List<LibraryTrack> tracks,
  required int index,
  required bool reorderable,
  required ValueChanged<String> onUnlike,
}) {
  final t = tracks[index];
  return SwipeToQueue(
    key: ValueKey('liked-row-${t.videoId}'),
    slot: index,
    videoId: t.videoId,
    title: t.title,
    artist: t.artist,
    thumbnail: t.thumbnail,
    duration: t.durationValue,
    child: TrackTile(
      imageUrl: sizedThumb(t.thumbnail, ThumbnailSize.tile),
      title: t.title,
      subtitle: t.artist,
      onTap: () => pc.playAllMedia(tracks.map((x) => x.toMediaItem()).toList(),
          startIndex: index),
      onLongPress: () => showTrackActionsSheet(
        context,
        videoId: t.videoId,
        title: t.title,
        artist: t.artist,
        thumbnail: t.thumbnail,
        duration: t.durationValue,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Unlike song',
            icon: Icon(Icons.favorite_rounded,
                color: Theme.of(context).colorScheme.primary),
            onPressed: () {
              LibraryService.unlike(t.videoId);
              onUnlike(t.videoId);
            },
          ),
          if (reorderable)
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.drag_handle_rounded,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    ),
  );
}

