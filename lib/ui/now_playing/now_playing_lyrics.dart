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

  void _shareCurrentLine(BuildContext context) {
    final song = pc.currentSong.value;
    if (song == null) return;
    final artist = YtMusicService.cleanArtistLabel(song.artist ?? '');
    String line = '';
    if (lyrics.hasSynced.value && lyrics.parsedLyrics.isNotEmpty) {
      final idx = lyrics.activeIndex.value;
      if (idx >= 0 && idx < lyrics.parsedLyrics.length) {
        line = lyrics.parsedLyrics[idx].text.trim();
      } else {
        line = lyrics.parsedLyrics.first.text.trim();
      }
    } else if (lyrics.plainLyrics.value.isNotEmpty) {
      line = lyrics.plainLyrics.value
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    }
    if (line.isEmpty) return;
    AppHaptics.light();
    ShareHelper.shareLyricLine(
      line: line,
      title: prettyTitle(song.title),
      artist: prettyTitle(artist),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Obx(() {
      final open = lyrics.isOpen.value;
      final theme = Theme.of(context);
      final cs = theme.colorScheme;
      final viewPad = MediaQuery.viewPaddingOf(context);
      final glow = Get.isRegistered<DynamicColorController>()
          ? Get.find<DynamicColorController>().accent.value
          : cs.primary;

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
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Atmospheric top glow echoing the playing track.
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color.alphaBlend(
                                    glow.withValues(alpha: 0.24),
                                    cs.surfaceContainerHigh,
                                  ),
                                  Color.alphaBlend(
                                    glow.withValues(alpha: 0.07),
                                    cs.surface,
                                  ),
                                  cs.surface,
                                ],
                                stops: const [0.0, 0.28, 0.72],
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              top: viewPad.top + 8,
                              bottom: viewPad.bottom + 12,
                            ),
                            child: Column(
                              children: [
                                // ── Top header: Collapse | Song pill | More ─
                                _LyricsHeader(
                                  pc: pc,
                                  onClose: lyrics.closeLyrics,
                                  onMore: () =>
                                      _TopBar()._showMoreSheet(context),
                                ),
                                const SizedBox(height: 8),

                                // ── Lyrics canvas with soft top/bottom fade ─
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

                                // ── Action chips + wavy seek + transport ───
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 8, 20, 0),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildActionChips(context, theme, cs),
                                      const SizedBox(height: 12),
                                      _SeekBar(pc: pc),
                                      const SizedBox(height: 14),
                                      _LyricsTransportRow(pc: pc),
                                    ],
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
    });
  }

  Widget _buildActionChips(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Obx(() {
      final hasSynced = lyrics.hasSynced.value;
      final isFocus = lyrics.focusMode.value;
      final canShare = lyrics.isAvailable.value;
      final offsetMs = lyrics.syncOffsetMs.value;
      final offsetLabel = offsetMs == 0
          ? 'Sync'
          : '${offsetMs > 0 ? '+' : ''}${(offsetMs / 1000).toStringAsFixed(1)}s';

      return Row(
        children: [
          _LyricsActionChip(
            icon: Icons.ios_share_rounded,
            label: 'Share line',
            onTap: canShare ? () => _shareCurrentLine(context) : null,
          ),
          if (hasSynced) ...[
            const SizedBox(width: 8),
            _LyricsActionChip(
              icon: Icons.tune_rounded,
              label: offsetLabel,
              highlighted: offsetMs != 0,
              onTap: () => _showSyncSheet(context),
            ),
          ],
          const Spacer(),
          if (hasSynced)
            _LyricsActionChip(
              icon: isFocus
                  ? Icons.center_focus_strong_rounded
                  : Icons.lyrics_outlined,
              label: isFocus ? 'Focus' : 'Synced',
              highlighted: true,
              onTap: () {
                AppHaptics.light();
                lyrics.toggleFocusMode();
              },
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
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                AppHaptics.light();
                pc.seek(lyrics.parsedLyrics[i].timestamp);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: active ? 12 : 9,
                ),
                decoration: BoxDecoration(
                  // Soft translucent frosted highlight — blends seamlessly into
                  // any artwork-tinted gradient instead of a harsh black block.
                  color: active
                      ? cs.onSurface.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      width: active ? 3.5 : 0,
                      height: active ? 22 : 0,
                      margin: EdgeInsets.only(right: active ? 12 : 0),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Expanded(
                      child: AnimatedOpacity(
                        opacity: active ? 1.0 : (isPast ? 0.38 : 0.56),
                        duration: const Duration(milliseconds: 360),
                        curve: Curves.easeOutCubic,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutCubic,
                          style: (theme.textTheme.titleLarge ?? const TextStyle())
                              .copyWith(
                            fontSize: active ? 20.5 : 18.5,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w500,
                            height: 1.32,
                            letterSpacing: -0.2,
                            color: cs.onSurface,
                          ),
                          child: Text(lyrics.parsedLyrics[i].text),
                        ),
                      ),
                    ),
                  ],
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

class _LyricsHeader extends StatelessWidget {
  final PlayerController pc;
  final VoidCallback onClose;
  final VoidCallback onMore;

  const _LyricsHeader({
    required this.pc,
    required this.onClose,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          IconButton.filledTonal(
            tooltip: 'Close lyrics',
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
            ),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 24),
            onPressed: onClose,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Obx(() {
              final song = pc.currentSong.value;
              final thumb =
                  sizedThumb(song?.artUri?.toString(), ThumbnailSize.tile);
              final artist = prettyTitle(
                YtMusicService.cleanArtistLabel(song?.artist ?? ''),
              );
              return Container(
                height: 44,
                padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    ClipOval(
                      child: thumb.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: thumb,
                              width: 34,
                              height: 34,
                              memCacheWidth: 100,
                              memCacheHeight: 100,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => _artFallback(cs),
                            )
                          : _artFallback(cs),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prettyTitle(song?.title ?? 'Nothing playing'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                          if (artist.isNotEmpty)
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                height: 1.15,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
          const SizedBox(width: 10),
          IconButton.filledTonal(
            tooltip: 'More options',
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
            ),
            icon: const Icon(Icons.more_vert_rounded, size: 22),
            onPressed: onMore,
          ),
        ],
      ),
    );
  }

  Widget _artFallback(ColorScheme cs) => Container(
        width: 34,
        height: 34,
        color: cs.surfaceContainerHigh,
        child: Icon(
          Icons.music_note_rounded,
          size: 16,
          color: cs.onSurfaceVariant,
        ),
      );
}

class _LyricsActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback? onTap;

  const _LyricsActionChip({
    required this.icon,
    required this.label,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bg = highlighted
        ? cs.primaryContainer.withValues(alpha: 0.52)
        : cs.surfaceContainerLow;
    final fg = highlighted ? cs.primary : cs.onSurface;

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
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Obx(() {
          final liked = pc.isCurrentSongLiked.value;
          return IconButton(
            isSelected: liked,
            tooltip: liked ? 'Unlike song' : 'Like song',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: pc.toggleLike,
            icon: Icon(
              Icons.favorite_border_rounded,
              size: 24,
              color: cs.primary,
            ),
            selectedIcon: Icon(
              Icons.favorite_rounded,
              size: 24,
              color: cs.primary,
            ),
          );
        }),
        IconButton.filledTonal(
          tooltip: 'Previous track',
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: cs.surfaceContainerLow,
            foregroundColor: cs.onSurface,
          ),
          onPressed: pc.prev,
          icon: const Icon(Icons.skip_previous_rounded, size: 26),
        ),
        Obx(() {
          final state = pc.buttonState.value;
          final playing = state == PlayButtonState.playing;
          final loading = state == PlayButtonState.loading;
          return Semantics(
            button: true,
            label: loading ? 'Loading' : (playing ? 'Pause' : 'Play'),
            child: Material(
              color: loading ? cs.primary.withValues(alpha: 0.72) : cs.primary,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: loading
                    ? null
                    : () {
                        AppHaptics.medium();
                        playing ? pc.pause() : pc.play();
                      },
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: Center(
                    child: loading
                        ? SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: cs.onPrimary,
                            ),
                          )
                        : Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 34,
                            color: cs.onPrimary,
                          ),
                  ),
                ),
              ),
            ),
          );
        }),
        IconButton.filledTonal(
          tooltip: 'Next track',
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: cs.surfaceContainerLow,
            foregroundColor: cs.onSurface,
          ),
          onPressed: pc.next,
          icon: const Icon(Icons.skip_next_rounded, size: 26),
        ),
        IconButton(
          tooltip: 'Queue',
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => showQueueSheet(context),
          icon: Icon(
            Icons.queue_music_rounded,
            size: 24,
            color: cs.onSurface.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }
}
