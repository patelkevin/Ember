part of 'now_playing_screen.dart';

// ── Queue bottom sheet ─────────────────────────────────────────────────────

void showQueueSheet(BuildContext context) {
  final pc = Get.find<PlayerController>();
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => Theme(
      data: theme,
      child: DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.4,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: SheetHandle(),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenMargin, 14, AppSpacing.screenMargin - 4, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Up next',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    QueueClearButton(pc: pc),
                  ],
                ),
              ),
              Expanded(
                child: QueueView(
                  controller: scrollCtrl,
                  bottomPadding: bottomInset + 24,
                ),
              ),
            ],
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
