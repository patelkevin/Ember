part of 'now_playing_screen.dart';

// ── Lyrics overlay ───────────────────────────────────────────────────────────

class _LyricsOverlay extends StatefulWidget {
  @override
  State<_LyricsOverlay> createState() => _LyricsOverlayState();
}

class _LyricsOverlayState extends State<_LyricsOverlay> {
  final lyrics = Get.find<LyricsController>();
  final pc = Get.find<PlayerController>();
  late final Worker _posWorker;
  late final Worker _activeWorker;
  late final Worker _openWorker;
  late final Worker _modeWorker;
  final ItemScrollController _itemScroll = ItemScrollController();

  // Slightly above vertical center so past and upcoming lines frame the
  // highlighted active lyric card comfortably.
  static const double _activeAlignment = 0.42;

  @override
  void initState() {
    super.initState();
    // Always sync playback position so both the live lyric pill on Now Playing
    // and this overlay stay current without needing a reset on close.
    lyrics.updatePlaybackPosition(pc.progressBarState.value.current);
    _posWorker = ever(pc.progressBarState, (ProgressBarState s) {
      lyrics.updatePlaybackPosition(s.current);
    });
    _activeWorker = ever(lyrics.activeIndex, (int i) {
      if (!lyrics.isOpen.value || !lyrics.hasSynced.value) return;
      if (lyrics.focusMode.value) return;
      if (i < 0 || !_itemScroll.isAttached) return;
      _itemScroll.scrollTo(
        index: i,
        alignment: _activeAlignment,
        duration: const Duration(milliseconds: 560),
        curve: Curves.easeOutQuint,
      );
    });
    _openWorker = ever(lyrics.isOpen, (bool open) {
      if (open) _centerNow();
    });
    _modeWorker = ever(lyrics.focusMode, (_) => _centerNow());
  }

  void _centerNow() {
    if (!lyrics.hasSynced.value || lyrics.focusMode.value) return;
    final i = lyrics.activeIndex.value;
    if (i < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_itemScroll.isAttached) {
        _itemScroll.jumpTo(index: i, alignment: _activeAlignment);
      }
    });
  }

  @override
  void dispose() {
    _posWorker.dispose();
    _activeWorker.dispose();
    _openWorker.dispose();
    _modeWorker.dispose();
    lyrics.closeLyrics();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Obx(() {
      final open = lyrics.isOpen.value;
      final theme = Theme.of(context);
      final cs = theme.colorScheme;
      final viewPad = MediaQuery.viewPaddingOf(context);

      return Positioned.fill(
        child: IgnorePointer(
          ignoring: !open,
          child: AnimatedSwitcher(
            duration: reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 300),
            reverseDuration: reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) {
              if (reducedMotion) return child;
              final slide = Tween<Offset>(
                begin: const Offset(0, 0.045),
                end: Offset.zero,
              ).animate(anim);
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(position: slide, child: child),
              );
            },
            child: !open
                ? const SizedBox.shrink(key: ValueKey('lyrics-closed'))
                : RepaintBoundary(
                    key: const ValueKey('lyrics-open'),
                    child: Material(
                      color: cs.surface,
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: viewPad.top + 8,
                          bottom: viewPad.bottom + 14,
                        ),
                        child: Column(
                          children: [
                            // ── Full-bleed centered lyrics with fade ─────
                            Expanded(
                              child: ShaderMask(
                                    blendMode: BlendMode.dstIn,
                                    shaderCallback: (rect) =>
                                        const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.white,
                                        Colors.white,
                                        Colors.transparent,
                                      ],
                                      stops: [0.0, 0.07, 0.90, 1.0],
                                    ).createShader(rect),
                                    child: Obx(() {
                                      if (!lyrics.hasSynced.value) {
                                        return SingleChildScrollView(
                                          key: const ValueKey('lyrics-plain'),
                                          padding: const EdgeInsets.fromLTRB(
                                            24,
                                            24,
                                            24,
                                            48,
                                          ),
                                          child: Text(
                                            lyrics.plainLyrics.value.isEmpty
                                                ? 'No lyrics available'
                                                : lyrics.plainLyrics.value,
                                            style: theme.textTheme.titleLarge
                                                ?.copyWith(
                                              color: cs.onSurface
                                                  .withValues(alpha: 0.85),
                                              height: 1.6,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        );
                                      }
                                      return AnimatedSwitcher(
                                        duration: reducedMotion
                                            ? Duration.zero
                                            : const Duration(milliseconds: 260),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, anim) {
                                          if (reducedMotion) return child;
                                          return FadeTransition(
                                            opacity: anim,
                                            child: ScaleTransition(
                                              scale: Tween<double>(
                                                begin: 0.97,
                                                end: 1.0,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: lyrics.focusMode.value
                                            ? KeyedSubtree(
                                                key: const ValueKey(
                                                  'lyrics-focus',
                                                ),
                                                child: _focusLyrics(theme, cs),
                                              )
                                            : KeyedSubtree(
                                                key: const ValueKey(
                                                  'lyrics-full',
                                                ),
                                                child: _fullLyrics(theme, cs),
                                              ),
                                      );
                                    }),
                                  ),
                                ),

                                // ── Compact track bar + seek + controls ────
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(24, 10, 24, 0),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildCompactTrackBar(context, theme, cs),
                                      const SizedBox(height: 16),
                                      _SeekBar(pc: pc),
                                      const SizedBox(height: 20),
                                      _LyricsTransportRow(pc: pc),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
      });
    }

  Widget _buildCompactTrackBar(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Obx(() {
      final song = pc.currentSong.value;
      final thumb = sizedThumb(song?.artUri?.toString(), ThumbnailSize.tile);
      final artist = prettyTitle(
        YtMusicService.cleanArtistLabel(song?.artist ?? ''),
      );
      final hasSynced = lyrics.hasSynced.value;
      return Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: thumb.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: thumb,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Container(
                      width: 48,
                      height: 48,
                      color: cs.surfaceContainerHigh,
                      child: Icon(Icons.music_note_rounded,
                          color: cs.onSurfaceVariant),
                    ),
                  )
                : Container(
                    width: 48,
                    height: 48,
                    color: cs.surfaceContainerHigh,
                    child: Icon(Icons.music_note_rounded,
                        color: cs.onSurfaceVariant),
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
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (artist.isNotEmpty)
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Connected Close/Expand + More pill buttons
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: cs.surfaceContainerHigh,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(18),
                  right: Radius.circular(6),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: lyrics.closeLyrics,
                  child: Tooltip(
                    message: 'Close lyrics',
                    child: SizedBox(
                      width: 44,
                      height: 42,
                      child: Icon(
                        Icons.close_fullscreen_rounded,
                        size: 20,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Material(
                color: cs.surfaceContainerHigh,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(6),
                  right: Radius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => hasSynced
                      ? _showSyncSheet(context)
                      : _TopBar()._showMoreSheet(context),
                  child: Tooltip(
                    message: hasSynced ? 'Lyrics sync' : 'More options',
                    child: SizedBox(
                      width: 44,
                      height: 42,
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 20,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    });
  }

  void _showSyncSheet(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: cs.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, bottomInset + 24),
        child: Obx(() {
          final ms = lyrics.syncOffsetMs.value;
          final label = '${ms > 0 ? '+' : ''}${(ms / 1000).toStringAsFixed(1)}s';
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lyrics sync',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Nudge timing if this track starts early or late.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _LyricsActionChip(
                    icon: Icons.remove_rounded,
                    label: '0.5s',
                    onTap: () {
                      AppHaptics.light();
                      lyrics.nudgeOffset(-500);
                    },
                  ),
                  Text(
                    label,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: ms == 0 ? cs.onSurface : cs.primary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  _LyricsActionChip(
                    icon: Icons.add_rounded,
                    label: '0.5s',
                    onTap: () {
                      AppHaptics.light();
                      lyrics.nudgeOffset(500);
                    },
                  ),
                ],
              ),
              if (ms != 0) ...[
                const SizedBox(height: 14),
                Center(
                  child: TextButton(
                    onPressed: () {
                      AppHaptics.light();
                      lyrics.resetOffset();
                    },
                    child: const Text('Reset to 0.0s'),
                  ),
                ),
              ],
            ],
          );
        }),
      ),
    );
  }

  // ── Full scrolling lyrics ─────────────────────────────────────────────────
  Widget _fullLyrics(ThemeData theme, ColorScheme cs) {
    return ScrollablePositionedList.builder(
      itemScrollController: _itemScroll,
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 120),
      itemCount: lyrics.parsedLyrics.length,
      itemBuilder: (_, i) {
        return Obx(() {
          final cur = lyrics.activeIndex.value;
          final active = i == cur;
          final isPast = i < cur;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                AppHaptics.light();
                pc.seek(lyrics.parsedLyrics[i].timestamp);
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: AnimatedOpacity(
                  opacity: active ? 1.0 : (isPast ? 0.30 : 0.36),
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    textAlign: TextAlign.center,
                    style: (theme.textTheme.headlineSmall ?? const TextStyle())
                        .copyWith(
                      fontSize: active ? 27 : 23,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      height: 1.28,
                      letterSpacing: -0.3,
                      color: cs.onSurface,
                    ),
                    child: Text(
                      lyrics.parsedLyrics[i].text,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          );
        });
      },
    );
  }

  // ── Focus view (current line only) ────────────────────────────────────────
  Widget _focusLyrics(ThemeData theme, ColorScheme cs) {
    return Obx(() {
      final i = lyrics.activeIndex.value;
      final lines = lyrics.parsedLyrics;

      Widget lineAt(int idx, {required bool active}) {
        if (idx < 0 || idx >= lines.length) return const SizedBox(height: 24);
        return Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: active ? 14 : 8,
          ),
          decoration: active
              ? BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                )
              : null,
          child: Text(
            lines[idx].text,
            textAlign: TextAlign.center,
            style: (active
                    ? (theme.textTheme.headlineSmall ?? const TextStyle())
                    : (theme.textTheme.titleLarge ?? const TextStyle()))
                .copyWith(
              color: active
                  ? cs.onSurface
                  : cs.onSurface.withValues(alpha: 0.36),
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              height: 1.35,
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) {
            final isIncoming = child.key == ValueKey(i);
            final slide = Tween<Offset>(
              begin: Offset(0, isIncoming ? 0.14 : -0.14),
              end: Offset.zero,
            ).animate(anim);
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(position: slide, child: child),
            );
          },
          child: Column(
            key: ValueKey(i),
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (i < 0)
                Text(
                  '♪',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontSize: 40,
                    color: cs.onSurface.withValues(alpha: 0.3),
                  ),
                )
              else ...[
                lineAt(i - 1, active: false),
                const SizedBox(height: 18),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    AppHaptics.light();
                    pc.seek(lines[i].timestamp);
                  },
                  child: lineAt(i, active: true),
                ),
                const SizedBox(height: 18),
                lineAt(i + 1, active: false),
              ],
            ],
          ),
        ),
      );
    });
  }
}

class _LyricsActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _LyricsActionChip({
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bg = cs.surfaceContainerLow;
    final fg = cs.onSurface;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LyricsTransportRow extends StatelessWidget {
  final PlayerController pc;
  const _LyricsTransportRow({required this.pc});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Controls(pc: pc),
        const SizedBox(height: 16),
        _SecondaryBar(pc: pc),
      ],
    );
  }
}
