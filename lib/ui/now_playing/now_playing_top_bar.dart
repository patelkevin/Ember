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
    int selectedHours = 0;
    int selectedMinutes = 15;
    bool finishCurrentSong = false;
    bool fadeOut = true;
    final hoursCtrl = FixedExtentScrollController(initialItem: selectedHours);
    final minsCtrl = FixedExtentScrollController(initialItem: selectedMinutes);

    showDialog<void>(
      context: context,
      builder: (dlgCtx) => Theme(
        data: theme,
        child: StatefulBuilder(
          builder: (dlgCtx, setState) => Dialog(
            backgroundColor: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              child: Obx(() {
                final end = pc.sleepTimerEnd.value;
                final bar = pc.progressBarState.value;
                final remaining = bar.total - bar.current;
                final canEndOfTrack = remaining > Duration.zero;
                final queue = pc.audioHandler.queue.value;
                final curId = pc.currentSong.value?.id;
                final curIdx = curId == null
                    ? -1
                    : queue.indexWhere((m) => m.id == curId);
                Duration queueRemaining =
                    remaining > Duration.zero ? remaining : Duration.zero;
                if (curIdx >= 0) {
                  for (var i = curIdx + 1; i < queue.length; i++) {
                    queueRemaining += queue[i].duration ?? Duration.zero;
                  }
                }
                final canEndOfQueue = queueRemaining > Duration.zero;
                final totalDuration = Duration(
                  hours: selectedHours,
                  minutes: selectedMinutes,
                );
                final canStart = totalDuration > Duration.zero;

                Widget buildWheel({
                  required FixedExtentScrollController controller,
                  required int count,
                  required int currentValue,
                  required ValueChanged<int> onChanged,
                }) {
                  return Container(
                    height: 128,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListWheelScrollView.useDelegate(
                      controller: controller,
                      itemExtent: 56,
                      physics: const FixedExtentScrollPhysics(),
                      perspective: 0.002,
                      diameterRatio: 1.8,
                      onSelectedItemChanged: (v) {
                        AppHaptics.selection();
                        onChanged(v);
                      },
                      childDelegate: ListWheelChildLoopingListDelegate(
                        children: List.generate(count, (i) {
                          final isSelected = i == currentValue;
                          return Center(
                            child: Text(
                              i.toString().padLeft(2, '0'),
                              style: theme.textTheme.displayMedium?.copyWith(
                                color: isSelected
                                    ? cs.onSurface
                                    : cs.onSurfaceVariant
                                        .withValues(alpha: 0.55),
                                fontWeight: isSelected
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                fontSize: isSelected ? 46 : 38,
                                height: 1.0,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bedtime_outlined, color: cs.onSurface, size: 28),
                    const SizedBox(height: 10),
                    Text(
                      'Sleep timer',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (end != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Pauses in ${_formatSleepRemaining(end)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    // HH : MM dual scroll wheel picker
                    Row(
                      children: [
                        Expanded(
                          child: buildWheel(
                            controller: hoursCtrl,
                            count: 24,
                            currentValue: selectedHours,
                            onChanged: (v) =>
                                setState(() => selectedHours = v),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            ':',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Expanded(
                          child: buildWheel(
                            controller: minsCtrl,
                            count: 60,
                            currentValue: selectedMinutes,
                            onChanged: (v) =>
                                setState(() => selectedMinutes = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Connected pill quick buttons: End of song | End of queue
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: 'End of song',
                            child: Material(
                              color: canEndOfTrack
                                  ? cs.surfaceContainer
                                  : cs.surfaceContainerLowest,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(999),
                                right: Radius.circular(6),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: canEndOfTrack
                                    ? () {
                                        AppHaptics.light();
                                        pc.setSleepTimer(remaining);
                                        Navigator.pop(dlgCtx);
                                        Get.snackbar(
                                          'Sleep timer',
                                          'Playback will pause at end of song',
                                          snackPosition: SnackPosition.BOTTOM,
                                          backgroundColor:
                                              cs.surfaceContainerHigh,
                                          colorText: cs.onSurface,
                                        );
                                      }
                                    : null,
                                child: SizedBox(
                                  height: 44,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.music_note_rounded,
                                            size: 17,
                                            color: canEndOfTrack
                                                ? cs.onSurface
                                                : cs.onSurfaceVariant),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            'End of song',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                              color: canEndOfTrack
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: 'End of queue',
                            child: Material(
                              color: canEndOfQueue
                                  ? cs.surfaceContainer
                                  : cs.surfaceContainerLowest,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(6),
                                right: Radius.circular(999),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: canEndOfQueue
                                    ? () {
                                        AppHaptics.light();
                                        pc.setSleepTimer(queueRemaining);
                                        Navigator.pop(dlgCtx);
                                        Get.snackbar(
                                          'Sleep timer',
                                          'Playback will pause at end of queue',
                                          snackPosition: SnackPosition.BOTTOM,
                                          backgroundColor:
                                              cs.surfaceContainerHigh,
                                          colorText: cs.onSurface,
                                        );
                                      }
                                    : null,
                                child: SizedBox(
                                  height: 44,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.queue_music_rounded,
                                            size: 17,
                                            color: canEndOfQueue
                                                ? cs.onSurface
                                                : cs.onSurfaceVariant),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            'End of queue',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                              color: canEndOfQueue
                                                  ? cs.onSurface
                                                  : cs.onSurfaceVariant,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Stacked rounded dark checkbox option cards
                    Material(
                      color: cs.surfaceContainerLowest,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(20),
                        bottom: Radius.circular(6),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          AppHaptics.selection();
                          setState(
                              () => finishCurrentSong = !finishCurrentSong);
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Finish current song',
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        color: cs.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Keep playing until the final song ends',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Checkbox(
                                value: finishCurrentSong,
                                onChanged: (v) {
                                  AppHaptics.selection();
                                  setState(
                                      () => finishCurrentSong = v ?? false);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Material(
                      color: cs.surfaceContainerLowest,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                        bottom: Radius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          AppHaptics.selection();
                          setState(() => fadeOut = !fadeOut);
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Fade out',
                                      style:
                                          theme.textTheme.titleSmall?.copyWith(
                                        color: cs.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Lower the volume over the last 30 seconds',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Checkbox(
                                value: fadeOut,
                                onChanged: (v) {
                                  AppHaptics.selection();
                                  setState(() => fadeOut = v ?? true);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    // Bottom actions: tonal Reset pill | Cancel | Start
                    Row(
                      children: [
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: const StadiumBorder(),
                            backgroundColor: end != null
                                ? cs.surfaceContainerHigh
                                : cs.surfaceContainerLowest,
                            foregroundColor: end != null
                                ? cs.onSurface
                                : cs.onSurfaceVariant,
                          ),
                          onPressed: end != null
                              ? () {
                                  AppHaptics.light();
                                  pc.cancelSleepTimer();
                                  Navigator.pop(dlgCtx);
                                  Get.snackbar(
                                    'Sleep timer',
                                    'Sleep timer turned off',
                                    snackPosition: SnackPosition.BOTTOM,
                                    backgroundColor: cs.surfaceContainerHigh,
                                    colorText: cs.onSurface,
                                  );
                                }
                              : null,
                          child: const Text('Reset'),
                        ),
                        const Spacer(),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            AppHaptics.light();
                            Navigator.pop(dlgCtx);
                          },
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: const StadiumBorder(),
                            backgroundColor: cs.primary,
                            foregroundColor: cs.onPrimary,
                          ),
                          onPressed: canStart
                              ? () {
                                  AppHaptics.light();
                                  final target =
                                      finishCurrentSong && canEndOfTrack
                                          ? totalDuration + remaining
                                          : totalDuration;
                                  pc.setSleepTimer(target);
                                  Navigator.pop(dlgCtx);
                                  final mins = target.inMinutes;
                                  Get.snackbar(
                                    'Sleep timer',
                                    'Playback will pause in $mins min',
                                    snackPosition: SnackPosition.BOTTOM,
                                    backgroundColor: cs.surfaceContainerHigh,
                                    colorText: cs.onSurface,
                                  );
                                }
                              : null,
                          child: const Text('Start'),
                        ),
                      ],
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      hoursCtrl.dispose();
      minsCtrl.dispose();
    });
  }

  String _formatSleepRemaining(DateTime end) {
    final diff = end.difference(DateTime.now());
    if (diff.isNegative || diff.inSeconds < 60) return '<1 min';
    final mins = (diff.inSeconds / 60).ceil();
    return '$mins min';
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
      backgroundColor: cs.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => Theme(
        data: theme,
        child: SingleChildScrollView(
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
              const SizedBox(height: 10),
              // ── Volume slider card ────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Obx(() {
                    final vol = pc.volume.value.clamp(0.0, 100.0);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Volume',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 12,
                                ),
                                child: Slider(
                                  year2023: false,
                                  min: 0,
                                  max: 100,
                                  value: vol,
                                  onChanged: pc.setVolume,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 42,
                              child: Text(
                                '${vol.round()}%',
                                textAlign: TextAlign.end,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }),
                ),
              ),
              const SizedBox(height: 10),
              // ── Connected 3-action quick grid ─────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(18),
                          right: Radius.circular(6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            final song = pc.currentSong.value;
                            if (song != null) {
                              showAddToPlaylistSheet(context, song);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 6,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.playlist_add_rounded,
                                    color: cs.onSurface, size: 22),
                                const SizedBox(height: 6),
                                Text(
                                  'Add to playlist',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(6),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            _showQualitySheet(context);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 6,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.high_quality_rounded,
                                    color: cs.onSurface, size: 22),
                                const SizedBox(height: 6),
                                Text(
                                  'Quality',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(6),
                          right: Radius.circular(18),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 6,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.share_rounded,
                                    color: cs.onSurface, size: 22),
                                const SizedBox(height: 6),
                                Text(
                                  'Share',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // ── Grouped card 1: View artist · Song details ────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Obx(() {
                      final song = pc.currentSong.value;
                      final artist = prettyTitle(
                        YtMusicService.cleanArtistLabel(song?.artist ?? ''),
                      );
                      final primary = artist.split(',').first.trim();
                      return Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                          bottom: Radius.circular(6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          enabled: primary.isNotEmpty,
                          leading: Icon(Icons.person_outline_rounded,
                              color: cs.onSurface),
                          title: Text('View artist',
                              style: theme.textTheme.bodyLarge
                                  ?.copyWith(color: cs.onSurface, fontSize: 15)),
                          subtitle: primary.isNotEmpty
                              ? Text(primary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant))
                              : null,
                          onTap: primary.isNotEmpty
                              ? () {
                                  Navigator.pop(sheetCtx);
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ArtistScreen(name: primary),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      );
                    }),
                    const SizedBox(height: 2),
                    Material(
                      color: cs.surfaceContainerLow,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                        bottom: Radius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: Icon(Icons.info_outline_rounded,
                            color: cs.onSurface),
                        title: Text('Song details',
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(color: cs.onSurface, fontSize: 15)),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _showSongInfoSheet(context, pc);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // ── Grouped card 2: Download · Speed · Sleep · Clear queue ─
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Obx(() {
                      final dc = Get.find<DownloadController>();
                      final song = pc.currentSong.value;
                      final id = song?.id ?? '';
                      final done = dc.isDownloaded(id);
                      final busy = dc.isDownloading(id);
                      return Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                          bottom: Radius.circular(6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Icon(
                            done
                                ? Icons.download_done_rounded
                                : Icons.download_rounded,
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
                              ? EmberLoadingIndicator(
                                  size: 22, color: cs.onSurface)
                              : (done
                                  ? Text('Tap to remove',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                          color: cs.onSurfaceVariant))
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
                                        onPressed: () =>
                                            Navigator.pop(dlgCtx, false),
                                        child: const Text('Cancel'),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dlgCtx, true),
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
                        ),
                      );
                    }),
                    const SizedBox(height: 2),
                    Obx(() {
                      final s = pc.playbackSpeed.value;
                      final label = s == s.roundToDouble()
                          ? '${s.toStringAsFixed(0)}.0x'
                          : '${s}x';
                      return Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(6),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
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
                        ),
                      );
                    }),
                    const SizedBox(height: 2),
                    Obx(() {
                      final end = pc.sleepTimerEnd.value;
                      final active = end != null;
                      return Material(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(6),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Icon(
                            active
                                ? Icons.bedtime_rounded
                                : Icons.bedtime_outlined,
                            color: active ? cs.primary : cs.onSurface,
                          ),
                          title: Text(
                            'Sleep timer',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: active ? cs.primary : cs.onSurface,
                              fontSize: 15,
                              fontWeight:
                                  active ? FontWeight.w600 : FontWeight.w400,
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
                        ),
                      );
                    }),
                    const SizedBox(height: 2),
                    StreamBuilder<List<MediaItem>>(
                      stream: pc.audioHandler.queue,
                      initialData: pc.audioHandler.queue.value,
                      builder: (_, snap) {
                        final canClear =
                            (snap.data ?? const <MediaItem>[]).length > 1;
                        return Material(
                          color: cs.surfaceContainerLow,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                            bottom: Radius.circular(20),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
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
                                    : cs.onSurfaceVariant
                                        .withValues(alpha: 0.45),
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
                                      if (sheetCtx.mounted) {
                                        Navigator.pop(sheetCtx);
                                      }
                                    }
                                  }
                                : null,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

