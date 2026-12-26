part of 'library_screen.dart';

// ── Downloads ────────────────────────────────────────────────────────────────

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pc = Get.find<PlayerController>();
    final dc = Get.find<DownloadController>();

    return Scaffold(
      backgroundColor: cs.surface,
      body: ScreenWithMiniPlayer(
        reserveSpace: true,
        child: Obx(() {
          final downloads = dc.downloads;
          final downloading = dc.downloading;

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                backgroundColor: cs.surface,
                pinned: true,
                leadingWidth: kAppBarLeadingWidth,
                leading: const AppBarBackButton(),
                title: Text('Downloads',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                // Icon edges land on the screen margin, mirroring the back button.
                actionsPadding:
                    const EdgeInsets.only(right: AppSpacing.screenMargin - 12),
                actions: [
                  if (downloads.isNotEmpty)
                    IconButton(
                      tooltip: 'Play all downloads',
                      icon: Icon(Icons.play_circle_fill_rounded,
                          color: cs.primary, size: 30),
                      onPressed: () => pc.playAllMedia(
                          downloads.map((t) => t.toMediaItem()).toList()),
                    ),
                ],
              ),

              // ── Play / Shuffle ──────────────────────────────────────────
              if (downloads.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.screenMargin,
                        8, AppSpacing.screenMargin, AppSpacing.gutter),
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
                                downloads.map((t) => t.toMediaItem()).toList()),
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
                                downloads.map((t) => t.toMediaItem()).toList()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // ── In-progress downloads ───────────────────────────────────
              if (downloading.isNotEmpty)
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final t = downloading[i];
                      return Obx(() {
                        final p = dc.progress[t.videoId] ?? 0.0;
                        return TrackTile(
                          imageUrl: sizedThumb(t.thumbnail, ThumbnailSize.tile),
                          title: t.title,
                          subtitle:
                              'Downloading… ${(p * 100).clamp(0, 100).toStringAsFixed(0)}%',
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  value: p == 0 ? null : p,
                                  strokeWidth: 2.5,
                                  color: cs.primary,
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.close_rounded,
                                    color: cs.onSurfaceVariant),
                                tooltip: 'Cancel download',
                                onPressed: () => dc.cancelDownload(t.videoId),
                              ),
                            ],
                          ),
                          onTap: () {},
                        );
                      });
                    },
                    childCount: downloading.length,
                  ),
                ),

              // ── Completed downloads / empty state ───────────────────────
              if (downloads.isEmpty && downloading.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.download_rounded,
                    title: 'No downloads yet',
                    message:
                        'Tap the “…” menu on a song and choose Download to\nsave it for offline listening.',
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final t = downloads[i];
                      return SwipeToQueue(
                        slot: i,
                        videoId: t.videoId,
                        title: t.title,
                        artist: t.artist,
                        thumbnail: t.thumbnail,
                        duration: t.durationValue,
                        child: TrackTile(
                          imageUrl: sizedThumb(t.thumbnail, ThumbnailSize.tile),
                          title: t.title,
                          subtitle: t.artist,
                          trailing: IconButton(
                            tooltip: 'Delete download',
                            icon: Icon(Icons.delete_outline_rounded,
                                color: cs.onSurfaceVariant),
                            onPressed: () => dc.delete(t.videoId),
                          ),
                          onTap: () => pc.playAllMedia(
                              downloads.map((x) => x.toMediaItem()).toList(),
                              startIndex: i),
                          onLongPress: () => showTrackActionsSheet(
                            context,
                            videoId: t.videoId,
                            title: t.title,
                            artist: t.artist,
                            thumbnail: t.thumbnail,
                            duration: t.durationValue,
                          ),
                        ),
                      );
                    },
                    childCount: downloads.length,
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          );
        }),
      ),
    );
  }
}
