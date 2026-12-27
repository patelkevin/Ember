part of 'now_playing_screen.dart';

class _SeekBar extends StatelessWidget {
  final PlayerController pc;
  const _SeekBar({required this.pc});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final bar = pc.progressBarState.value;
      final playing = pc.buttonState.value == PlayButtonState.playing;
      return WavySeekBar(
        current: bar.current,
        total: bar.total,
        isPlaying: playing,
        onSeek: pc.seek,
      );
    });
  }
}

/// Expressive thick M3 progress bar: wavy active track while playing, flat
/// when paused or under reduced motion, disabled when [total] is zero, and
/// supports tap + drag seeking without jumping back on release.
class WavySeekBar extends StatefulWidget {
  final Duration current;
  final Duration total;
  final bool isPlaying;
  final ValueChanged<Duration> onSeek;

  const WavySeekBar({
    super.key,
    required this.current,
    required this.total,
    required this.isPlaying,
    required this.onSeek,
  });

  @override
  State<WavySeekBar> createState() => _WavySeekBarState();
}

class _WavySeekBarState extends State<WavySeekBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  double? _dragMs;
  double? _pendingSeekMs;
  DateTime? _pendingUntil;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncWaveTicker();
  }

  @override
  void didUpdateWidget(covariant WavySeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncWaveTicker();
    if (_pendingSeekMs != null) {
      final diff = (widget.current.inMilliseconds - _pendingSeekMs!).abs();
      final expired =
          _pendingUntil != null && DateTime.now().isAfter(_pendingUntil!);
      if (diff <= 1500 || expired) {
        _pendingSeekMs = null;
        _pendingUntil = null;
      }
    }
  }

  void _syncWaveTicker() {
    final active = widget.isPlaying &&
        widget.total > Duration.zero &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (active) {
      if (!_wave.isAnimating) _wave.repeat();
    } else {
      if (_wave.isAnimating) _wave.stop();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  double _fractionToMs(double localDx, double width) {
    final totalMs = widget.total.inMilliseconds.toDouble();
    if (totalMs <= 0 || width <= 0) return 0;
    return (localDx / width).clamp(0.0, 1.0) * totalMs;
  }

  void _commitSeek(double targetMs) {
    final totalMs = widget.total.inMilliseconds.toDouble();
    final clamped = targetMs.clamp(0.0, totalMs);
    setState(() {
      _dragMs = null;
      _pendingSeekMs = clamped;
      _pendingUntil = DateTime.now().add(const Duration(milliseconds: 700));
    });
    widget.onSeek(Duration(milliseconds: clamped.round()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final totalMs = widget.total.inMilliseconds.toDouble();
    final enabled = totalMs > 0;
    final effectiveMs = enabled
        ? (_dragMs ??
                _pendingSeekMs ??
                widget.current.inMilliseconds.toDouble())
            .clamp(0.0, totalMs)
        : 0.0;
    final fraction = enabled ? (effectiveMs / totalMs).clamp(0.0, 1.0) : 0.0;
    final displayCurrent = Duration(milliseconds: effectiveMs.round());
    final remaining = widget.total - displayCurrent;

    final timeStyle = theme.textTheme.labelMedium?.copyWith(
      color: cs.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final animateWave = widget.isPlaying &&
        enabled &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);

    return Column(
      children: [
        Semantics(
          label: 'Seek slider',
          enabled: enabled,
          value: fmtDuration(displayCurrent),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: enabled
                    ? (d) => _commitSeek(_fractionToMs(d.localPosition.dx, width))
                    : null,
                onHorizontalDragStart: enabled
                    ? (d) => setState(
                        () => _dragMs = _fractionToMs(d.localPosition.dx, width))
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (d) => setState(
                        () => _dragMs = _fractionToMs(d.localPosition.dx, width))
                    : null,
                onHorizontalDragEnd: enabled
                    ? (_) {
                        if (_dragMs != null) _commitSeek(_dragMs!);
                      }
                    : null,
                onHorizontalDragCancel: enabled
                    ? () => setState(() => _dragMs = null)
                    : null,
                child: SizedBox(
                  height: 36,
                  width: double.infinity,
                  child: AnimatedBuilder(
                    animation: _wave,
                    builder: (_, __) => CustomPaint(
                      painter: _WavyTrackPainter(
                        fraction: fraction,
                        phase: animateWave ? _wave.value * 2 * math.pi : 0.0,
                        waveAmplitude: animateWave ? 2.4 : 0.0,
                        enabled: enabled,
                        activeColor: cs.secondary,
                        inactiveColor: enabled
                            ? cs.surfaceContainerHighest
                            : cs.onSurface.withValues(alpha: 0.14),
                        thumbColor: cs.secondary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(fmtDuration(displayCurrent), style: timeStyle),
            Text(
              '-${fmtDuration(remaining.isNegative ? Duration.zero : remaining)}',
              style: timeStyle,
            ),
          ],
        ),
      ],
    );
  }
}

class _WavyTrackPainter extends CustomPainter {
  final double fraction;
  final double phase;
  final double waveAmplitude;
  final bool enabled;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;

  const _WavyTrackPainter({
    required this.fraction,
    required this.phase,
    required this.waveAmplitude,
    required this.enabled,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const strokeW = 9.0;
    const trackLeft = 8.0;
    final trackRight = math.max(trackLeft, size.width - 8.0);
    final trackW = trackRight - trackLeft;
    final activeX = trackLeft + trackW * fraction;

    final inactivePaint = Paint()
      ..color = inactiveColor
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (!enabled) {
      canvas.drawLine(
        Offset(trackLeft, cy),
        Offset(trackRight, cy),
        inactivePaint,
      );
      return;
    }

    // Inactive segment right of thumb.
    if (activeX < trackRight) {
      canvas.drawLine(
        Offset(activeX, cy),
        Offset(trackRight, cy),
        inactivePaint,
      );
    }

    // Active segment: wavy while playing, straight when paused.
    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (activeX > trackLeft) {
      if (waveAmplitude <= 0.05) {
        canvas.drawLine(
          Offset(trackLeft, cy),
          Offset(activeX, cy),
          activePaint,
        );
      } else {
        final path = Path()..moveTo(trackLeft, cy);
        const step = 3.0;
        const wavelength = 28.0;
        for (double x = trackLeft; x <= activeX; x += step) {
          final t = (x - trackLeft) / wavelength * 2 * math.pi;
          // Taper amplitude smoothly near both ends so it meets the thumb cleanly.
          final edgeFade = math.min(
            1.0,
            math.min((x - trackLeft) / 10.0, (activeX - x) / 10.0),
          );
          final y = cy + math.sin(t - phase) * waveAmplitude * edgeFade;
          path.lineTo(x, y);
        }
        path.lineTo(activeX, cy);
        canvas.drawPath(path, activePaint);
      }
    }

    // Vertical pill thumb handle (M3 Expressive slider thumb).
    final thumbPaint = Paint()
      ..color = thumbColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(activeX, cy), width: 6, height: 20),
        const Radius.circular(3),
      ),
      thumbPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _WavyTrackPainter old) =>
      old.fraction != fraction ||
      old.phase != phase ||
      old.waveAmplitude != waveAmplitude ||
      old.enabled != enabled ||
      old.activeColor != activeColor ||
      old.inactiveColor != inactiveColor;
}

class _Controls extends StatelessWidget {
  final PlayerController pc;
  const _Controls({required this.pc});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Material(
          color: cs.onSurface.withValues(alpha: 0.14),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: pc.prev,
            child: Semantics(
              button: true,
              label: 'Previous track',
              child: SizedBox(
                width: 66,
                height: 66,
                child: Icon(
                  Icons.skip_previous_rounded,
                  size: 30,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Obx(() => _RoundPlayButton(
                state: pc.buttonState.value,
                onTap: () {
                  AppHaptics.medium();
                  pc.buttonState.value == PlayButtonState.playing
                      ? pc.pause()
                      : pc.play();
                },
              )),
        ),
        const SizedBox(width: 12),
        Material(
          color: cs.onSurface.withValues(alpha: 0.14),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: pc.next,
            child: Semantics(
              button: true,
              label: 'Next track',
              child: SizedBox(
                width: 66,
                height: 66,
                child: Icon(
                  Icons.skip_next_rounded,
                  size: 30,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundPlayButton extends StatefulWidget {
  final PlayButtonState state;
  final VoidCallback onTap;

  const _RoundPlayButton({required this.state, required this.onTap});

  @override
  State<_RoundPlayButton> createState() => _RoundPlayButtonState();
}

class _RoundPlayButtonState extends State<_RoundPlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final playing = widget.state == PlayButtonState.playing;
    final loading = widget.state == PlayButtonState.loading;
    final double radius = _pressed ? 20 : 33;

    return Semantics(
      button: true,
      label: loading ? 'Loading' : (playing ? 'Pause' : 'Play'),
      child: AnimatedContainer(
        duration:
            reducedMotion ? Duration.zero : const Duration(milliseconds: 160),
        curve: AppMotion.emphasized,
        height: 66,
        decoration: BoxDecoration(
          color:
              loading ? cs.secondary.withValues(alpha: 0.72) : cs.secondary,
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTapDown: loading ? null : (_) => setState(() => _pressed = true),
            onTapUp: loading ? null : (_) => setState(() => _pressed = false),
            onTapCancel: loading ? null : () => setState(() => _pressed = false),
            onTap: loading ? null : widget.onTap,
            child: Center(
              child: loading
                  ? EmberLoadingIndicator(
                      size: 28,
                      color: cs.onSecondary,
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 30,
                          color: cs.onSecondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          playing ? 'Pause' : 'Play',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: cs.onSecondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 19,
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
}

/// Wide pill-shaped M3 Expressive Play/Pause button that morphs its corner
/// radius between playing (pill `32`), paused (`18`), and pressed (`14`).
class NowPlayingPlayButton extends StatefulWidget {
  final PlayButtonState state;
  final VoidCallback onTap;

  const NowPlayingPlayButton({
    super.key,
    required this.state,
    required this.onTap,
  });

  @override
  State<NowPlayingPlayButton> createState() => _NowPlayingPlayButtonState();
}

class _NowPlayingPlayButtonState extends State<NowPlayingPlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final playing = widget.state == PlayButtonState.playing;
    final loading = widget.state == PlayButtonState.loading;

    final double radius = _pressed ? 14 : (playing ? 32 : 18);

    return Semantics(
      button: true,
      label: loading ? 'Loading' : (playing ? 'Pause' : 'Play'),
      child: AnimatedContainer(
        duration:
            reducedMotion ? Duration.zero : const Duration(milliseconds: 180),
        curve: AppMotion.emphasized,
        width: 144,
        height: 64,
        decoration: BoxDecoration(
          color: loading ? cs.primary.withValues(alpha: 0.72) : cs.primary,
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTapDown: loading ? null : (_) => setState(() => _pressed = true),
            onTapUp: loading ? null : (_) => setState(() => _pressed = false),
            onTapCancel: loading ? null : () => setState(() => _pressed = false),
            onHighlightChanged: loading
                ? null
                : (highlighted) {
                    if (_pressed != highlighted) {
                      setState(() => _pressed = highlighted);
                    }
                  },
            onTap: loading ? null : widget.onTap,
            child: Center(
              child: loading
                  ? EmberLoadingIndicator(
                      size: 30,
                      color: cs.onPrimary,
                    )
                  : Icon(
                      playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 36,
                      color: cs.onPrimary,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Volume (desktop) ────────────────────────────────────────────────────────
// Mirrors the desktop NowPlayingBar's volume control: a mute-aware icon + a
// 0–100 slider bound to PlayerController.volume / setVolume. Tapping the icon
// toggles mute by restoring the pre-mute level.
class _VolumeBar extends StatefulWidget {
  final PlayerController pc;
  const _VolumeBar({required this.pc});

  @override
  State<_VolumeBar> createState() => _VolumeBarState();
}

class _VolumeBarState extends State<_VolumeBar> {
  // Remembers the level to restore when un-muting via the icon tap.
  double _lastNonZero = 100;

  IconData _iconFor(double v) {
    if (v <= 0) return Icons.volume_off_rounded;
    if (v < 50) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final pc = widget.pc;
    return Obx(() {
      final vol = pc.volume.value;
      if (vol > 0) _lastNonZero = vol;
      // Short, right-aligned control (matches the desktop mini-player's ~110px
      // slider) rather than a full-width bar that reads like a second seek bar.
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          IconButton(
            tooltip: vol > 0 ? 'Mute' : 'Unmute',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              AppHaptics.light();
              pc.setVolume(vol > 0 ? 0 : _lastNonZero);
            },
            icon: Icon(_iconFor(vol),
                size: 22, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          SizedBox(
            width: 110,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 4,
                activeTrackColor: Theme.of(context).colorScheme.primary,
                inactiveTrackColor:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                thumbColor: Theme.of(context).colorScheme.onSurface,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(
                min: 0,
                max: 100,
                value: vol.clamp(0, 100),
                onChanged: pc.setVolume,
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// Custom Material 3 Expressive-inspired connected button group for Now Playing.
///
/// Flutter 3.50.1 (`package:flutter/material.dart`) does not ship a stock
/// Expressive connected button group, so this is built with standard Material
/// primitives using semantic [ColorScheme] roles, 48 dp touch targets,
/// press-state corner tightening, `Semantics(button: true, toggled: ...)`,
/// and reduced-motion support.
class _SecondaryBar extends StatelessWidget {
  final PlayerController pc;
  const _SecondaryBar({required this.pc});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              _ExpressiveGroupButton(
                icon: Icons.queue_music_rounded,
                tooltip: 'Queue',
                selected: false,
                isFirst: true,
                onPressed: () => showQueueSheet(context),
              ),
              Obx(() {
                final active = pc.sleepTimerEnd.value != null;
                return _ExpressiveGroupButton(
                  icon: Icons.bedtime_outlined,
                  selectedIcon: Icons.bedtime_rounded,
                  tooltip: 'Sleep timer',
                  selected: active,
                  onPressed: () => _TopBar()._showSleepTimerSheet(context, pc),
                );
              }),
              Obx(() {
                final active = pc.isShuffleEnabled.value;
                return _ExpressiveGroupButton(
                  icon: Icons.shuffle_rounded,
                  tooltip: active ? 'Shuffle on' : 'Shuffle off',
                  selected: active,
                  onPressed: pc.toggleShuffle,
                );
              }),
              if (Get.isRegistered<LyricsController>())
                Obx(() {
                  final lc = Get.find<LyricsController>();
                  final active = lc.isOpen.value;
                  return _ExpressiveGroupButton(
                    icon: Icons.lyrics_outlined,
                    selectedIcon: Icons.lyrics_rounded,
                    tooltip: active ? 'Close lyrics' : 'Lyrics',
                    selected: active,
                    onPressed: () =>
                        active ? lc.closeLyrics() : lc.openLyrics(),
                  );
                }),
              Obx(() {
                final active = pc.isLoopEnabled.value;
                return _ExpressiveGroupButton(
                  icon: Icons.repeat_rounded,
                  selectedIcon: Icons.repeat_one_rounded,
                  tooltip: active ? 'Repeat one on' : 'Repeat off',
                  selected: active,
                  isLast: true,
                  onPressed: pc.toggleLoop,
                );
              }),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Semantics(
          button: true,
          label: 'More options',
          child: Tooltip(
            message: 'More options',
            child: Material(
              color: cs.surfaceContainerHigh,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  AppHaptics.light();
                  _TopBar()._showMoreSheet(context);
                },
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 22,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpressiveGroupButton extends StatefulWidget {
  final IconData icon;
  final IconData? selectedIcon;
  final String tooltip;
  final bool selected;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onPressed;

  const _ExpressiveGroupButton({
    required this.icon,
    this.selectedIcon,
    required this.tooltip,
    required this.selected,
    this.isFirst = false,
    this.isLast = false,
    required this.onPressed,
  });

  @override
  State<_ExpressiveGroupButton> createState() => _ExpressiveGroupButtonState();
}

class _ExpressiveGroupButtonState extends State<_ExpressiveGroupButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 200);

    // M3 Expressive connected button group geometry:
    // - Unselected: snug 2 dp gap, 24 dp outer ends, 8 dp inner corners.
    // - Selected: full pill (24 dp), high-contrast primary/onPrimary fill,
    //   and extra breathing gap (3 dp each side) around the expanded pill.
    // - Pressed: tightens corners slightly for tactile feedback.
    final BorderRadius radius = widget.selected
        ? BorderRadius.circular(24)
        : _pressed
            ? BorderRadius.circular(12)
            : BorderRadius.horizontal(
                left: Radius.circular(widget.isFirst ? 24 : 8),
                right: Radius.circular(widget.isLast ? 24 : 8),
              );

    final double hMargin = widget.selected ? 3.5 : 1.0;

    return Expanded(
      flex: widget.selected ? 12 : 10,
      child: Semantics(
        button: true,
        toggled: widget.selected,
        label: widget.tooltip,
        child: Tooltip(
          message: widget.tooltip,
          child: AnimatedPadding(
            duration: duration,
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.only(
              left: widget.isFirst && !widget.selected ? 0 : hMargin,
              right: widget.isLast && !widget.selected ? 0 : hMargin,
            ),
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              height: 48,
              decoration: BoxDecoration(
                color: widget.selected ? cs.primary : cs.surfaceContainerHigh,
                borderRadius: radius,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onHighlightChanged: (v) {
                    if (_pressed != v) setState(() => _pressed = v);
                  },
                  onTap: () {
                    AppHaptics.selection();
                    widget.onPressed();
                  },
                  child: Center(
                    child: Icon(
                      widget.selected
                          ? (widget.selectedIcon ?? widget.icon)
                          : widget.icon,
                      size: 22,
                      color: widget.selected
                          ? cs.onPrimary
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

