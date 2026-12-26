import 'dart:math' as math;

import 'package:flutter/material.dart';

/// In-app startup screen shown immediately while Hive boxes, auth, and the
/// audio service finish initializing on cold start.
class EmberStartupScreen extends StatefulWidget {
  const EmberStartupScreen({
    super.key,
    required this.progress,
    this.statusText = 'Preparing your library',
    this.errorMessage,
    this.failedBoxName,
    this.onRetry,
    this.onResetCorruptBox,
  });

  /// Initialization progress from 0.0 to 1.0.
  final double progress;

  /// Caption displayed beneath the wavy progress indicator.
  final String statusText;

  /// Optional startup error message shown with a Retry button.
  final String? errorMessage;

  /// When a specific Hive box failed to open, its name.
  final String? failedBoxName;

  /// Retries app initialization.
  final VoidCallback? onRetry;

  /// After user confirmation, renames the corrupt box file (keeping it on disk)
  /// and starts that box fresh.
  final Future<void> Function()? onResetCorruptBox;

  @override
  State<EmberStartupScreen> createState() => _EmberStartupScreenState();
}

class _EmberStartupScreenState extends State<EmberStartupScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final clamped = widget.progress.clamp(0.08, 1.0);

    return Scaffold(
      backgroundColor: const Color(0xFF0C0D11),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle ambient radial glow behind the centered logo.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.06),
                radius: 0.65,
                colors: [
                  Color(0x282E3342),
                  Color(0x000C0D11),
                ],
              ),
            ),
          ),

          // Centered icon + wordmark + tagline.
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: 32,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 96,
                      height: 96,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Ember',
                  style: (theme.textTheme.headlineMedium ?? const TextStyle())
                      .copyWith(
                    color: const Color(0xFFF2F3F7),
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Listening, uninterrupted',
                  style: (theme.textTheme.bodyMedium ?? const TextStyle())
                      .copyWith(
                    color: const Color(0xFFA0A4B0),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    letterSpacing: 0.1,
                  ),
                ),
              ],
            ),
          ),

          // Bottom wavy progress indicator + status caption (or error/recovery UI).
          Positioned(
            left: 24,
            right: 24,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 44),
                child: widget.errorMessage != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.errorMessage!,
                            textAlign: TextAlign.center,
                            style: (theme.textTheme.bodyMedium ??
                                    const TextStyle())
                                .copyWith(
                              color: const Color(0xFFFFB4AB),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (widget.onRetry != null)
                                FilledButton(
                                  onPressed: widget.onRetry,
                                  child: const Text('Retry'),
                                ),
                              if (widget.failedBoxName != null &&
                                  widget.onResetCorruptBox != null)
                                OutlinedButton(
                                  onPressed: () =>
                                      _confirmResetBox(context),
                                  child: Text(
                                    'Reset "${widget.failedBoxName}" box',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 120,
                            height: 18,
                            child: AnimatedBuilder(
                              animation: _waveCtrl,
                              builder: (context, _) {
                                return CustomPaint(
                                  painter: _WavyProgressPainter(
                                    progress: clamped,
                                    phase: reduceMotion
                                        ? 0.0
                                        : _waveCtrl.value * math.pi * 2,
                                    activeColor: const Color(0xFFAAC7FF),
                                    trackColor: const Color(0xFF2B2E36),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            widget.statusText,
                            style: (theme.textTheme.labelMedium ??
                                    const TextStyle())
                                .copyWith(
                              color: const Color(0xFFA0A4B0),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmResetBox(BuildContext context) async {
    final name = widget.failedBoxName;
    final reset = widget.onResetCorruptBox;
    if (name == null || reset == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset "$name" storage?'),
        content: const Text(
          'The damaged file will be renamed and kept on your device '
          '(not deleted), and Ember will start this storage box fresh.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Rename & start fresh'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await reset();
    }
  }
}

class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final double phase;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const stroke = 3.2;
    final splitX = (size.width * progress).clamp(stroke, size.width);

    // Remaining flat track on the right.
    if (splitX < size.width - stroke) {
      final trackPaint = Paint()
        ..color = trackColor
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(splitX + 4, cy),
        Offset(size.width - stroke / 2, cy),
        trackPaint,
      );
    }

    // Active wavy portion on the left.
    final path = Path();
    const amplitude = 3.2;
    const wavelength = 22.0;
    const step = 1.5;
    const startX = stroke / 2;

    for (double x = startX; x <= splitX; x += step) {
      final y = cy + math.sin((x / wavelength) * math.pi * 2 - phase) * amplitude;
      if (x == startX) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, activePaint);
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter old) =>
      old.progress != progress ||
      old.phase != phase ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}
