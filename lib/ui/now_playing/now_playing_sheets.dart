part of 'now_playing_screen.dart';

// ── Queue bottom sheet ─────────────────────────────────────────────────────

void showQueueSheet(BuildContext context) {
  final pc = Get.find<PlayerController>();
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  bool locked = true;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => Theme(
      data: theme,
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) => DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: SheetHandle(),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.screenMargin,
                        14,
                        AppSpacing.screenMargin,
                        8,
                      ),
                      child: StreamBuilder<List<MediaItem>>(
                        stream: pc.audioHandler.queue,
                        initialData: pc.audioHandler.queue.value,
                        builder: (_, snap) {
                          final items = snap.data ?? const <MediaItem>[];
                          final count = items.length;
                          final totalDur = items.fold<Duration>(
                            Duration.zero,
                            (acc, m) => acc + (m.duration ?? Duration.zero),
                          );
                          final durText = totalDur > Duration.zero
                              ? ' · ${fmtDuration(totalDur)}'
                              : '';
                          final curTitle =
                              prettyTitle(pc.currentSong.value?.title ?? '');
                          return Container(
                            padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        curTitle.isNotEmpty
                                            ? curTitle
                                            : 'Up next',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                          color: cs.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$count ${count == 1 ? 'track' : 'tracks'}$durText',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Material(
                                  color: locked
                                      ? cs.surfaceContainerHigh
                                      : cs.primary,
                                  shape: const CircleBorder(),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () {
                                      AppHaptics.selection();
                                      setSheetState(() => locked = !locked);
                                    },
                                    child: Tooltip(
                                      message: locked
                                          ? 'Unlock to reorder queue'
                                          : 'Lock queue',
                                      child: SizedBox(
                                        width: 44,
                                        height: 44,
                                        child: Icon(
                                          locked
                                              ? Icons.lock_rounded
                                              : Icons.lock_open_rounded,
                                          size: 20,
                                          color: locked
                                              ? cs.onSurface
                                              : cs.onPrimary,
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
                    Expanded(
                      child: QueueView(
                        controller: scrollCtrl,
                        bottomPadding: bottomInset + 96,
                        locked: locked,
                      ),
                    ),
                  ],
                ),
                // Floating bottom action capsule + Collapse square button
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 16,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        height: 54,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: cs.shadow.withValues(alpha: 0.28),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Obx(() {
                              final active = pc.sleepTimerEnd.value != null;
                              return IconButton(
                                tooltip: 'Sleep timer',
                                isSelected: active,
                                onPressed: () =>
                                    _TopBar()._showSleepTimerSheet(context, pc),
                                style: IconButton.styleFrom(
                                  backgroundColor: active
                                      ? cs.primaryContainer
                                      : Colors.transparent,
                                ),
                                icon: Icon(
                                  active
                                      ? Icons.bedtime_rounded
                                      : Icons.bedtime_outlined,
                                  color: active
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface,
                                ),
                              );
                            }),
                            const SizedBox(width: 4),
                            Obx(() {
                              final active = pc.isShuffleEnabled.value;
                              return IconButton(
                                tooltip:
                                    active ? 'Shuffle on' : 'Shuffle off',
                                isSelected: active,
                                onPressed: pc.toggleShuffle,
                                style: IconButton.styleFrom(
                                  backgroundColor: active
                                      ? cs.primaryContainer
                                      : Colors.transparent,
                                ),
                                icon: Icon(
                                  Icons.shuffle_rounded,
                                  color: active
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface,
                                ),
                              );
                            }),
                            const SizedBox(width: 4),
                            Obx(() {
                              final active = pc.isLoopEnabled.value;
                              return IconButton(
                                tooltip:
                                    active ? 'Repeat one on' : 'Repeat off',
                                isSelected: active,
                                onPressed: pc.toggleLoop,
                                style: IconButton.styleFrom(
                                  backgroundColor: active
                                      ? cs.primaryContainer
                                      : Colors.transparent,
                                ),
                                icon: Icon(
                                  active
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                  color: active
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface,
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Material(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(18),
                        elevation: 4,
                        shadowColor: cs.shadow.withValues(alpha: 0.3),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(sheetCtx).maybePop(),
                          child: Tooltip(
                            message: 'Close queue',
                            child: SizedBox(
                              width: 54,
                              height: 54,
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: cs.onPrimary,
                                size: 28,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ── Add-to-playlist sheet ───────────────────────────────────────────────────

/// Bottom sheet to add [song] to one of the user's local playlists (or a new
/// one). Backed entirely by the existing LibraryService — no new storage.
void showAddToPlaylistSheet(BuildContext context, MediaItem song) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final track = LibraryTrack(
    videoId: song.id,
    title: song.title,
    artist: song.artist ?? '',
    thumbnail: song.artUri?.toString() ?? '',
    duration: song.duration != null ? fmtDuration(song.duration!) : '',
  );

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => Theme(
      data: theme,
      child: Builder(
        builder: (sheetCtx) {
          final playlists = LibraryService.getPlaylists();
          return GlassContainer(
            radius: AppRadius.xl,
            blur: 24,
            fill: cs.surfaceContainerHigh.withValues(alpha: 0.92),
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHandle(),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Text(
                        'Add to playlist',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(Icons.add_rounded, color: cs.onSurface),
                  ),
                  title: Text(
                    'New playlist',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  onTap: () async {
                    final name = await _promptNewPlaylistName(sheetCtx);
                    if (name == null || name.isEmpty) return;
                    final pl = LibraryService.createPlaylist(name);
                    LibraryService.addTrackToPlaylist(pl.id, track);
                    if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                    Get.snackbar('Added', 'Added to "${pl.name}"',
                        snackPosition: SnackPosition.BOTTOM,
                        backgroundColor: cs.surfaceContainerHigh,
                        colorText: cs.onSurface);
                  },
                ),
                if (playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No playlists yet — create one above.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: playlists.length,
                      itemBuilder: (_, i) {
                        final pl = playlists[i];
                        final contains =
                            pl.tracks.any((t) => t.videoId == track.videoId);
                        return TrackTile(
                          imageUrl:
                              sizedThumb(pl.thumbnailUrl, ThumbnailSize.tile),
                          title: pl.name,
                          subtitle: '${pl.tracks.length} songs',
                          trailing: contains
                              ? Icon(Icons.check_circle_rounded,
                                  color: cs.primary)
                              : Icon(Icons.add_circle_outline_rounded,
                                  color: cs.onSurfaceVariant),
                          onTap: () {
                            if (contains) {
                              Navigator.pop(sheetCtx);
                              Get.snackbar('Already added',
                                  'This song is already in "${pl.name}"',
                                  snackPosition: SnackPosition.BOTTOM,
                                  backgroundColor: cs.surfaceContainerHigh,
                                  colorText: cs.onSurface);
                              return;
                            }
                            LibraryService.addTrackToPlaylist(pl.id, track);
                            Navigator.pop(sheetCtx);
                            Get.snackbar('Added', 'Added to "${pl.name}"',
                                snackPosition: SnackPosition.BOTTOM,
                                backgroundColor: cs.surfaceContainerHigh,
                                colorText: cs.onSurface);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Small "name your playlist" dialog reused by the add-to-playlist sheet.
Future<String?> _promptNewPlaylistName(BuildContext context) async {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final controller = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (dlgCtx) => Theme(
        data: theme,
        child: AlertDialog(
          backgroundColor: cs.surfaceContainerHigh,
          title: Text(
            'New playlist',
            style: theme.textTheme.titleLarge?.copyWith(color: cs.onSurface),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurface),
            decoration: const InputDecoration(hintText: 'Playlist name'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dlgCtx),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () =>
                    Navigator.pop(dlgCtx, controller.text.trim()),
                child: const Text('Create')),
          ],
        ),
      ),
    );
  } finally {
    controller.dispose();
  }
}
