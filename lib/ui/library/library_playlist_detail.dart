part of 'library_screen.dart';

// ── Playlist detail ──────────────────────────────────────────────────────────

class PlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  late PlaylistSort _sort = LibraryService.getPlaylistSort(widget.playlistId);

  void _setSort(PlaylistSort next) {
    if (next == _sort) return;
    LibraryService.setPlaylistSort(widget.playlistId, next);
    setState(() => _sort = next);
  }

  LocalPlaylist? get _playlist {
    final all = LibraryService.getPlaylists();
    final i = all.indexWhere((p) => p.id == widget.playlistId);
    return i == -1 ? null : all[i];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pc = Get.find<PlayerController>();
    final pl = _playlist;

    if (pl == null) {
      return Scaffold(
        backgroundColor: cs.surface,
        body: const Center(child: Text('Playlist not found')),
      );
    }

    // What the user sees. The stored order is untouched by sorting; only
    // drag-and-drop rewrites it.
    final visible = _sort.apply(pl.tracks);

    return Scaffold(
      backgroundColor: cs.surface,
      body: ScreenWithMiniPlayer(
        reserveSpace: true,
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              backgroundColor: cs.surface,
              pinned: true,
              expandedHeight:
                  300 + 80 * MediaQuery.textScalerOf(context).scale(1),
              leadingWidth: kAppBarLeadingWidth,
              leading: const AppBarBackButton(),
              // Icon edges land on the screen margin, mirroring the back button.
              actionsPadding:
                  const EdgeInsets.only(right: AppSpacing.screenMargin - 12),
              actions: [
                PlaylistSortMenu(current: _sort, onSelected: _setSort),
                _PlaylistDownloadAction(playlist: pl),
                IconButton(
                  tooltip: 'Delete playlist',
                  icon: Icon(Icons.delete_outline_rounded, color: cs.onSurface),
                  onPressed: () {
                    LibraryService.deletePlaylist(pl.id);
                    Navigator.pop(context);
                  },
                ),
              ],
              flexibleSpace: DetailHeaderSpace(
                title: pl.name,
                // Sort, download and delete: three 48px icon buttons.
                actionsWidth: 3 * 48 + AppSpacing.screenMargin - 12,
                background: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.screenMargin, 72, AppSpacing.screenMargin, 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 180,
                        height: 180,
                        child: Builder(
                          builder: (context) {
                            final firstArt = pl.tracks
                                .map((t) => t.thumbnail)
                                .firstWhere(
                                  (u) => u.isNotEmpty,
                                  orElse: () => pl.thumbnailUrl,
                                );
                            return ArtImage(
                              url: sizedThumb(firstArt, ThumbnailSize.art),
                              size: 180,
                              radius: AppRadius.xl,
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                      // Flexible + maxLines keeps long imported playlist names
                      // (which can run 3+ lines) from overflowing the header.
                      Flexible(
                        child: Text(pl.name,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(height: 6),
                      Text(
                          '${pl.tracks.length} ${pl.tracks.length == 1 ? 'song' : 'songs'}',
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
            if (pl.tracks.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.playlist_add_rounded,
                  title: 'Empty playlist',
                  message: 'Add songs from the player’s “…” menu.',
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
              // `visible` is what the user sees; the stored order is only ever
              // edited by drag-and-drop, which is offered in custom mode alone —
              // reordering a date-sorted view would have no meaning to persist.
              if (_sort == PlaylistSort.custom)
                SliverReorderableList(
                  itemCount: visible.length,
                  onReorderItem: (oldIndex, newIndex) {
                    // onReorderItem provides post-removal newIndex; convert to
                    // LibraryService's pre-removal convention.
                    final rawNew = newIndex > oldIndex ? newIndex + 1 : newIndex;
                    LibraryService.reorderPlaylistTracks(
                        pl.id, oldIndex, rawNew);
                    setState(() {});
                  },
                  itemBuilder: (context, i) => _playlistRow(
                    context,
                    pc: pc,
                    playlistId: pl.id,
                    tracks: visible,
                    index: i,
                    reorderable: true,
                    onChanged: () => setState(() {}),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _playlistRow(
                      context,
                      pc: pc,
                      playlistId: pl.id,
                      tracks: visible,
                      index: i,
                      reorderable: false,
                      onChanged: () => setState(() {}),
                    ),
                    childCount: visible.length,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One playlist row. Shared by the reorderable (custom order) and plain
/// (date-sorted) lists so the two views can't drift apart.
///
/// The row carries its own key because SliverReorderableList requires one per
/// item; videoId is unique within a playlist (adds are de-duplicated), so it is
/// stable across a reorder in a way an index never would be.
Widget _playlistRow(
  BuildContext context, {
  required PlayerController pc,
  required String playlistId,
  required List<LibraryTrack> tracks,
  required int index,
  required bool reorderable,
  required VoidCallback onChanged,
}) {
  final t = tracks[index];
  return SwipeToQueue(
    key: ValueKey('pl-row-${t.videoId}'),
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
            tooltip: 'Remove from playlist',
            icon: Icon(Icons.remove_circle_outline_rounded,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            onPressed: () {
              LibraryService.removeTrackFromPlaylist(playlistId, t.videoId);
              onChanged();
            },
          ),
          // Drag from the handle only: a whole-row drag would fight the
          // swipe-to-queue gesture on the same row.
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
      onTap: () => pc.playAllMedia(tracks.map((x) => x.toMediaItem()).toList(),
          startIndex: index),
    ),
  );
}

