import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../domain/run_models.dart';

/// The short "Nice work!" screen after a Quick Run is saved: two green
/// ribbons sweep across a dark forest background, then the headline and the
/// run's numbers pop in. Tap anywhere to continue; the record screen also
/// closes it on its own after a moment.
class RunCelebrationView extends StatefulWidget {
  const RunCelebrationView({
    super.key,
    required this.record,
    required this.onDone,
  });

  final RunRecord record;
  final VoidCallback onDone;

  @override
  State<RunCelebrationView> createState() => _RunCelebrationViewState();
}

class _RunCelebrationViewState extends State<RunCelebrationView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Respect "remove animations" in the system accessibility settings.
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final ribbons = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
    );
    final text = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.35, 1, curve: Curves.elasticOut),
    );
    final fade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.35, 0.7, curve: Curves.easeOut),
    );

    final stats = [
      formatDistance(r.distanceMeters),
      formatTimer(r.durationSeconds),
      if (r.avgPaceSecondsPerKm != null)
        '${formatPace(r.avgPaceSecondsPerKm)} /km',
    ].join('  ·  ');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onDone,
      child: ColoredBox(
        color: const Color(0xFF07160F),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: ribbons,
              builder: (context, _) => CustomPaint(
                painter: _RibbonPainter(progress: ribbons.value),
              ),
            ),
            SafeArea(
              child: Center(
                child: FadeTransition(
                  opacity: fade,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.6, end: 1).animate(text),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(r.type.icon, color: Colors.white, size: 40),
                        const SizedBox(height: 12),
                        const Text(
                          'Nice work!',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 40,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          r.displayTitle,
                          style: const TextStyle(
                            color: AppColors.textOnDarkMuted,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          stats,
                          style: TextStyle(
                            color: context.eco.mintSoft,
                            fontSize: 14,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 24,
              child: SafeArea(
                top: false,
                child: FadeTransition(
                  opacity: fade,
                  child: const Text(
                    'Tap to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Two thick gradient ribbons, one sweeping in from the top right and one
/// along the bottom, drawn up to [progress] of their length.
class _RibbonPainter extends CustomPainter {
  _RibbonPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final w = size.width;
    final h = size.height;

    final top = Path()
      ..moveTo(w * 1.15, h * -0.02)
      ..cubicTo(w * 0.55, h * 0.06, w * 1.05, h * 0.26, w * 0.35, h * 0.30)
      ..cubicTo(w * -0.05, h * 0.32, w * 0.05, h * 0.18, w * -0.2, h * 0.16);

    final bottom = Path()
      ..moveTo(w * -0.2, h * 0.70)
      ..cubicTo(w * 0.25, h * 0.84, w * 0.65, h * 0.70, w * 1.2, h * 0.80);

    final stroke = math.max(w * 0.16, 48.0);
    _drawPartial(canvas, top, stroke, const [
      AppColors.mintGreen,
      AppColors.primaryGreen,
    ], size);
    _drawPartial(canvas, bottom, stroke * 0.9, const [
      AppColors.jade,
      AppColors.emerald,
    ], size);
  }

  void _drawPartial(
    Canvas canvas,
    Path path,
    double width,
    List<Color> colors,
    Size size,
  ) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(colors: colors).createShader(
        Offset.zero & size,
      );
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * progress), paint);
    }
  }

  @override
  bool shouldRepaint(_RibbonPainter old) => old.progress != progress;
}
