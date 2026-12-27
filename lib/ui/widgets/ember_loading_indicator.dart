import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Original Material 3 Expressive-inspired morphing loading indicator for Ember.
///
/// Renders a smooth harmonic polar contour that rotates gently while blending
/// between a 7-lobed bloom, a 5-petal star, and a 4-lobed clover. Uses only
/// [ColorScheme] roles and respects `MediaQuery.disableAnimations`.
class EmberLoadingIndicator extends StatefulWidget {
  const EmberLoadingIndicator({
    super.key,
    this.size = 36,
    this.color,
    this.containerColor,
    this.contained = false,
    this.semanticLabel = 'Loading',
  });

  /// Outer diameter in logical pixels.
  final double size;

  /// Foreground shape color; defaults to `colorScheme.primary`.
  final Color? color;

  /// Circular container fill when [contained] is true; defaults to
  /// `colorScheme.surfaceContainerHigh`.
  final Color? containerColor;

  /// Whether to wrap the morphing shape in a soft tonal circular container.
  final bool contained;

  final String semanticLabel;

  @override
  State<EmberLoadingIndicator> createState() => _EmberLoadingIndicatorState();
}

class _EmberLoadingIndicatorState extends State<EmberLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce != _reduceMotion) {
      _reduceMotion = reduce;
      if (reduce) {
        _controller
          ..stop()
          ..value = 0.0;
      } else if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (!reduce && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = widget.color ?? cs.primary;
    final bg = widget.containerColor ?? cs.surfaceContainerHigh;
    final glyphSize = widget.contained ? widget.size * 0.62 : widget.size;

    final glyph = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(glyphSize),
        painter: _EmberMorphPainter(
          progress: _controller,
          color: fg,
        ),
      ),
    );

    final content = widget.contained
        ? Container(
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: cs.shadow.withValues(alpha: 0.22),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: glyph,
          )
        : SizedBox(
            width: widget.size,
            height: widget.size,
            child: Center(child: glyph),
          );

    return Semantics(
      label: widget.semanticLabel,
      child: content,
    );
  }
}

class _EmberMorphPainter extends CustomPainter {
  _EmberMorphPainter({
    required this.progress,
    required this.color,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const int _segments = 96;
  static const List<int> _lobes = [7, 5, 4];
  static const List<double> _amps = [0.14, 0.19, 0.16];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.shortestSide * 0.39;
    final p = progress.value;

    // Determine which two contours we are morphing between.
    final scaled = p * _lobes.length;
    final idxA = scaled.floor() % _lobes.length;
    final idxB = (idxA + 1) % _lobes.length;
    final localT = Curves.easeInOutCubic.transform(scaled - scaled.floor());

    final rotation = p * math.pi * 2;
    final path = Path();

    for (var i = 0; i <= _segments; i++) {
      final theta = (i / _segments) * math.pi * 2;
      final rA = 1.0 + _amps[idxA] * math.cos(_lobes[idxA] * theta);
      final rB = 1.0 + _amps[idxB] * math.cos(_lobes[idxB] * theta);
      final r = baseRadius * (rA + (rB - rA) * localT);
      final angle = theta + rotation;
      final x = center.dx + r * math.cos(angle);
      final y = center.dy + r * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _EmberMorphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}

/// Pull-to-refresh wrapper that uses Flutter's native [RefreshIndicator.noSpinner]
/// scroll physics and overlays Ember's contained morphing loading indicator.
class EmberRefreshIndicator extends StatefulWidget {
  const EmberRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.displacement = 16.0,
    this.edgeOffset = 0.0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double displacement;
  final double edgeOffset;

  @override
  State<EmberRefreshIndicator> createState() => _EmberRefreshIndicatorState();
}

class _EmberRefreshIndicatorState extends State<EmberRefreshIndicator> {
  RefreshIndicatorStatus? _status;

  bool get _visible =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed ||
      _status == RefreshIndicatorStatus.snap ||
      _status == RefreshIndicatorStatus.refresh;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final animDuration =
        reduce ? Duration.zero : const Duration(milliseconds: 220);

    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: (status) {
            if (!mounted || status == _status) return;
            setState(() => _status = status);
          },
          child: widget.child,
        ),
        Positioned(
          top: widget.edgeOffset + widget.displacement,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: AnimatedSlide(
                duration: animDuration,
                curve: Curves.easeOutCubic,
                offset: _visible ? Offset.zero : const Offset(0, -1.6),
                child: AnimatedOpacity(
                  duration: animDuration,
                  opacity: _visible ? 1.0 : 0.0,
                  child: _visible
                      ? EmberLoadingIndicator(
                          size: 44,
                          contained: true,
                          color: cs.primary,
                          containerColor: cs.surfaceContainerHigh,
                          semanticLabel: 'Refreshing',
                        )
                      : const SizedBox.square(dimension: 44),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
