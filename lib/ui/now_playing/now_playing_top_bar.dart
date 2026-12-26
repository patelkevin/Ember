part of 'now_playing_screen.dart';

class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      children: [
        IconButton(
          tooltip: 'Collapse',
          icon: Icon(Icons.keyboard_arrow_down_rounded,
              size: 28, color: cs.onSurface.withValues(alpha: 0.72)),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'Now playing',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              Obx(() {
                final pc = Get.find<PlayerController>();
                final speed = pc.playbackSpeed.value;
                if ((speed - 1.0).abs() < 0.01) return const SizedBox.shrink();
                final label = speed == speed.roundToDouble()
                    ? '${speed.toStringAsFixed(0)}.0x'
                    : '${speed}x';
                return Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(label),
                    labelStyle: theme.textTheme.labelSmall?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                    side: BorderSide(color: cs.primary.withValues(alpha: 0.5)),
                    onPressed: () => _showSpeedSheet(context, pc),
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(width: 48),
      ],
    );
  }

  void _showQualitySheet(BuildContext context) {
    final pc = Get.find<PlayerController>();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Theme(
        data: theme,
        child: GlassContainer(
          radius: AppRadius.xl,
          fill: cs.surfaceContainerHigh.withValues(alpha: 0.92),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
          child: Obx(() {
            final options = pc.currentQualityOptions();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHandle(),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Streaming quality',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (options.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Only one quality is available for this track.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  ...options.map((opt) => ListTile(
                        leading: Icon(
                          opt.selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color:
                              opt.selected ? cs.primary : cs.onSurfaceVariant,
                        ),
                        title: Text(
                          opt.label,
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(color: cs.onSurface, fontSize: 15),
                        ),
                        trailing: Text(
                          opt.detail,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                        onTap: () {
                          if (!opt.selected) pc.setQuality(opt.pref);
                          Navigator.pop(sheetCtx);
                        },
                      )),
              ],
            );
          }),
        ),
      ),
    );
  }

  void _showSleepTimerSheet(BuildContext context, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => Theme(
        data: theme,
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 12, 8, bottomInset + 20),
          child: Obx(() {
            final end = pc.sleepTimerEnd.value;
            final bar = pc.progressBarState.value;
            final remaining = bar.total - bar.current;
            final canEndOfTrack = remaining > Duration.zero;
            const presets = [
              (label: '15 minutes', duration: Duration(minutes: 15)),
              (label: '30 minutes', duration: Duration(minutes: 30)),
              (label: '45 minutes', duration: Duration(minutes: 45)),
              (label: '60 minutes', duration: Duration(minutes: 60)),
            ];
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHandle(),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sleep timer',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (end != null)
                        Text(
                          _formatSleepRemaining(end),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Fades out over the last 30 seconds before pausing.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final p in presets)
                  ListTile(
                    leading: Icon(Icons.timer_outlined, color: cs.onSurface),
                    title: Text(p.label,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: cs.onSurface)),
                    onTap: () {
                      pc.setSleepTimer(p.duration);
                      Navigator.pop(sheetCtx);
                      Get.snackbar('Sleep timer',
                          'Playback will pause in ${p.label}',
                          snackPosition: SnackPosition.BOTTOM,
                          backgroundColor: cs.surfaceContainerHigh,
                          colorText: cs.onSurface);
                    },
                  ),
                ListTile(
                  enabled: canEndOfTrack,
                  leading: Icon(
                    Icons.skip_next_rounded,
                    color: canEndOfTrack
                        ? cs.onSurface
                        : cs.onSurfaceVariant.withValues(alpha: 0.45),
                  ),
                  title: Text(
                    'End of track',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: canEndOfTrack
                          ? cs.onSurface
                          : cs.onSurfaceVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  trailing: canEndOfTrack
                      ? Text(
                          fmtDuration(remaining),
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: cs.onSurfaceVariant),
                        )
                      : null,
                  onTap: canEndOfTrack
                      ? () {
                          pc.setSleepTimer(remaining);
                          Navigator.pop(sheetCtx);
                          Get.snackbar('Sleep timer',
                              'Playback will pause at end of track',
                              snackPosition: SnackPosition.BOTTOM,
                              backgroundColor: cs.surfaceContainerHigh,
                              colorText: cs.onSurface);
                        }
                      : null,
                ),
                ListTile(
                  leading: Icon(Icons.tune_rounded, color: cs.onSurface),
                  title: Text(
                    'Custom duration…',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onSurface),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _showCustomSleepDialog(context, pc);
                  },
                ),
                if (end != null)
                  ListTile(
                    leading: Icon(Icons.timer_off_outlined, color: cs.error),
                    title: Text(
                      'Turn off timer',
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: cs.error),
                    ),
                    onTap: () {
                      pc.cancelSleepTimer();
                      Navigator.pop(sheetCtx);
                      Get.snackbar('Sleep timer', 'Sleep timer turned off',
                          snackPosition: SnackPosition.BOTTOM,
                          backgroundColor: cs.surfaceContainerHigh,
                          colorText: cs.onSurface);
                    },
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }

  String _formatSleepRemaining(DateTime end) {
    final diff = end.difference(DateTime.now());
    if (diff.isNegative || diff.inSeconds < 60) return '<1 min';
    final mins = (diff.inSeconds / 60).ceil();
    return '$mins min';
  }

  void _showCustomSleepDialog(BuildContext context, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    var minutes = 20.0;
    showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setState) => AlertDialog(
          backgroundColor: cs.surfaceContainerHigh,
          title: Text('Custom sleep timer',
              style: theme.textTheme.titleMedium?.copyWith(
                  color: cs.onSurface, fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${minutes.round()} minutes',
                style: theme.textTheme.headlineSmall?.copyWith(
                    color: cs.primary, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Slider(
                value: minutes,
                min: 5,
                max: 240,
                divisions: 47,
                label: '${minutes.round()}m',
                onChanged: (v) => setState(() => minutes = v),
              ),
              Text(
                'Fades out over the last 30 seconds.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final m = minutes.round();
                pc.setSleepTimer(Duration(minutes: m));
                Navigator.pop(dlgCtx);
                Get.snackbar(
                  'Sleep timer',
                  'Playback will pause in $m minutes',
                  snackPosition: SnackPosition.BOTTOM,
                  backgroundColor: cs.surfaceContainerHigh,
                  colorText: cs.onSurface,
                );
              },
              child: const Text('Start'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSpeedSheet(BuildContext context, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Theme(
        data: theme,
        child: GlassContainer(
          radius: AppRadius.xl,
          fill: cs.surfaceContainerHigh.withValues(alpha: 0.92),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Obx(() {
            final current = pc.playbackSpeed.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: SheetHandle()),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Playback speed',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: (current - 1.0).abs() < 0.01
                          ? null
                          : pc.resetPlaybackSpeed,
                      child: const Text('Reset 1.0x'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PlayerController.speedSteps.map((rate) {
                    final selected = (current - rate).abs() < 0.01;
                    final label = rate == rate.roundToDouble()
                        ? '${rate.toStringAsFixed(0)}.0x'
                        : '${rate}x';
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      onSelected: (_) => pc.setPlaybackSpeed(rate),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Text(
                  'Pitch is preserved automatically.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  void _showSongInfoSheet(BuildContext context, PlayerController pc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final item = pc.currentSong.value;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Theme(
        data: theme,
        child: GlassContainer(
          radius: AppRadius.xl,
          fill: cs.surfaceContainerHigh.withValues(alpha: 0.92),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: FutureBuilder<Map<String, dynamic>>(
            future: pc.currentStreamStats(),
            builder: (_, snap) {
              final stats = snap.data ?? const <String, dynamic>{};
              final codec = (stats['codec'] as String?) ?? '—';
              final bitrateRaw = (stats['bitrate'] as num?)?.toInt() ?? 0;
              final bitrate = bitrateRaw > 0
                  ? '${(bitrateRaw / 1000).round()} kbps'
                  : '—';
              final route = (stats['route'] as String?) ?? '—';
              final cacheHit = stats['cacheHit'] == true ? 'Yes' : 'No';
              final network = (stats['network'] as String?) ?? '—';

              Widget row(String label, String value) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            value,
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(child: SheetHandle()),
                  const SizedBox(height: 12),
                  Text(
                    'Song info',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (item != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 12),
                  row('Codec', codec),
                  row('Bitrate', bitrate),
                  row('Route', route),
                  row('Cache hit', cacheHit),
                  row('Network', network),
                  row('Speed', '${pc.playbackSpeed.value}x'),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _showMoreSheet(BuildContext context) {
    final pc = Get.find<PlayerController>();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => Theme(
        data: theme,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4, 12, 4, bottomInset + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              // ── Track header row (art + title/artist + heart) ─────────
              Obx(() {
                final song = pc.currentSong.value;
                final liked = pc.isCurrentSongLiked.value;
                final thumb = sizedThumb(
                  song?.artUri?.toString(),
                  ThumbnailSize.card,
                );
                final artist = prettyTitle(
                  YtMusicService.cleanArtistLabel(song?.artist ?? ''),
                );
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 10, 10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: thumb.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: thumb,
                                width: 46,
                                height: 46,
                                filterQuality: FilterQuality.high,
                                memCacheWidth: 160,
                                memCacheHeight: 160,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  width: 46,
                                  height: 46,
                                  color: cs.surfaceContainerHigh,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : Container(
                                width: 46,
                                height: 46,
                                color: cs.surfaceContainerHigh,
                                child: Icon(
                                  Icons.music_note_rounded,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              prettyTitle(song?.title ?? 'Nothing playing'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (artist.isNotEmpty)
                              Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        isSelected: liked,
                        tooltip: liked ? 'Unlike song' : 'Like song',
                        onPressed: pc.toggleLike,
                        icon: Icon(
                          Icons.favorite_border_rounded,
                          color: cs.primary,
                        ),
                        selectedIcon: Icon(
                          Icons.favorite_rounded,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              Divider(
                height: 1,
                thickness: 1,
                indent: 16,
                endIndent: 16,
                color: cs.outlineVariant.withValues(alpha: 0.30),
              ),
              const SizedBox(height: 6),
              ListTile(
                visualDensity: const VisualDensity(vertical: -1),
                leading: Icon(Icons.playlist_add_rounded, color: cs.onSurface),
                title: Text('Add to playlist',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onSurface, fontSize: 15)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  final song = pc.currentSong.value;
                  if (song != null) showAddToPlaylistSheet(context, song);
                },
              ),
              Obx(() {
                final dc = Get.find<DownloadController>();
                final song = pc.currentSong.value;
                final id = song?.id ?? '';
                final done = dc.isDownloaded(id);
                final busy = dc.isDownloading(id);
                return ListTile(
                  visualDensity: const VisualDensity(vertical: -1),
                  leading: Icon(
                    done ? Icons.download_done_rounded : Icons.download_rounded,
                    color: done ? cs.primary : cs.onSurface,
                  ),
                  title: Text(
                      done
                          ? 'Downloaded'
                          : busy
                              ? 'Downloading…'
                              : 'Download',
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: cs.onSurface, fontSize: 15)),
                  trailing: busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: cs.onSurface))
                      : (done
                          ? Text('Tap to remove',
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant))
                          : null),
                  onTap: () async {
                    if (song == null) return;
                    final track = LibraryTrack(
                      videoId: song.id,
                      title: song.title,
                      artist: song.artist ?? '',
                      thumbnail: song.artUri?.toString() ?? '',
                      duration: song.duration != null
                          ? fmtDuration(song.duration!)
                          : '',
                    );
                    if (done) {
                      final confirmed = await showDialog<bool>(
                        context: sheetCtx,
                        builder: (dlgCtx) => Theme(
                          data: theme,
                          child: AlertDialog(
                            title: const Text('Remove download?'),
                            content: Text(
                                'Delete "${prettyTitle(song.title)}" from offline downloads?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dlgCtx, false),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(dlgCtx, true),
                                child: const Text('Remove'),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (confirmed == true) {
                        dc.delete(id);
                        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      }
                    } else if (!busy) {
                      Navigator.pop(sheetCtx);
                      dc.startDownload(track);
                    }
                  },
                );
              }),
              ListTile(
                visualDensity: const VisualDensity(vertical: -1),
                leading: Icon(Icons.high_quality_rounded, color: cs.onSurface),
                title: Text('Streaming quality',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onSurface, fontSize: 15)),
                trailing: Obx(() => Text(pc.currentQualityLabel(),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant))),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _showQualitySheet(context);
                },
              ),
              Obx(() {
                final s = pc.playbackSpeed.value;
                final label = s == s.roundToDouble()
                    ? '${s.toStringAsFixed(0)}.0x'
                    : '${s}x';
                return ListTile(
                  visualDensity: const VisualDensity(vertical: -1),
                  leading: Icon(Icons.speed_rounded, color: cs.onSurface),
                  title: Text('Playback speed',
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: cs.onSurface, fontSize: 15)),
                  trailing: Text(label,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant)),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _showSpeedSheet(context, pc);
                  },
                );
              }),
              ListTile(
                visualDensity: const VisualDensity(vertical: -1),
                leading: Icon(Icons.share_rounded, color: cs.onSurface),
                title: Text('Share',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onSurface, fontSize: 15)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  final song = pc.currentSong.value;
                  if (song != null) {
                    ShareHelper.shareSong(
                      videoId: song.id,
                      title: song.title,
                      artist: song.artist,
                    );
                  }
                },
              ),
              ListTile(
                visualDensity: const VisualDensity(vertical: -1),
                leading: Icon(Icons.info_outline_rounded, color: cs.onSurface),
                title: Text('Song info',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onSurface, fontSize: 15)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _showSongInfoSheet(context, pc);
                },
              ),
              Obx(() {
                final end = pc.sleepTimerEnd.value;
                final active = end != null;
                return ListTile(
                  visualDensity: const VisualDensity(vertical: -1),
                  leading: Icon(
                    active ? Icons.timer_rounded : Icons.timer_outlined,
                    color: active ? cs.primary : cs.onSurface,
                  ),
                  title: Text(
                    'Sleep timer',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: active ? cs.primary : cs.onSurface,
                      fontSize: 15,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  trailing: Text(
                    active ? _formatSleepRemaining(end) : 'Off',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: active ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _showSleepTimerSheet(context, pc);
                  },
                );
              }),
              StreamBuilder<List<MediaItem>>(
                stream: pc.audioHandler.queue,
                initialData: pc.audioHandler.queue.value,
                builder: (_, snap) {
                  final canClear = (snap.data ?? const <MediaItem>[]).length > 1;
                  return ListTile(
                    visualDensity: const VisualDensity(vertical: -1),
                    enabled: canClear,
                    leading: Icon(
                      Icons.playlist_remove_rounded,
                      color: canClear
                          ? cs.onSurface
                          : cs.onSurfaceVariant.withValues(alpha: 0.45),
                    ),
                    title: Text(
                      'Clear queue',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        color: canClear
                            ? cs.onSurface
                            : cs.onSurfaceVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    onTap: canClear
                        ? () async {
                            final confirmed = await showDialog<bool>(
                              context: sheetCtx,
                              builder: (dlgCtx) => Theme(
                                data: theme,
                                child: AlertDialog(
                                  title: const Text('Clear queue?'),
                                  content: const Text(
                                      'Removes upcoming songs while keeping the current track playing.'),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dlgCtx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dlgCtx, true),
                                      child: const Text('Clear'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (confirmed == true) {
                              pc.clearQueue();
                              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                            }
                          }
                        : null,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

