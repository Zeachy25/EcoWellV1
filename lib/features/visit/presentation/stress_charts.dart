import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';

// Pictures of the PSS-4 score (0 to 16, lower is calmer) used by the visit
// screens. They only draw the numbers they are given; nothing is calculated.

const _maxScore = 16;
const _before = Color(0xFFF0A35A);
const _worse = Color(0xFFE5735A);

/// Stress as a hill: the higher the score, the higher up the slope the
/// marker sits. Used for the starting point before a visit.
class StressHill extends StatelessWidget {
  const StressHill({super.key, required this.score, this.height = 300});

  final int score;
  final double height;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final dark = context.isDarkMode;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Starting stress score $score of $_maxScore',
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              const top = 40.0;
              final bottom = height - 16;
              final frac = (score / _maxScore).clamp(0.0, 1.0);
              final x = _HillPainter.slopeX(frac) * w;
              final y = bottom - frac * (bottom - top);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _HillPainter(
                        top: top,
                        bottom: bottom,
                        front: dark
                            ? const Color(0xFF24543B)
                            : const Color(0xFF9FD3B4),
                        back: dark
                            ? const Color(0xFF2F7A55)
                            : const Color(0xFF5FAF85),
                        grid: eco.cardBorder,
                        label: eco.textSecondary,
                      ),
                    ),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: still ? 0 : -60, end: 0),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutBack,
                    builder: (context, dy, child) => Positioned(
                      left: x - 50,
                      top: y - 62 + dy,
                      width: 100,
                      child: Opacity(
                        opacity: (1 + dy / 60).clamp(0.0, 1.0),
                        child: child,
                      ),
                    ),
                    child: _Pin(label: 'You · $score', color: eco.greenInk),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final onColor = context.isDarkMode ? const Color(0xFF0E1712) : Colors.white;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: onColor,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
        Container(width: 2, height: 18, color: color),
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.eco.surface,
            border: Border.all(color: color, width: 4),
          ),
        ),
      ],
    );
  }
}

class _HillPainter extends CustomPainter {
  _HillPainter({
    required this.top,
    required this.bottom,
    required this.front,
    required this.back,
    required this.grid,
    required this.label,
  });

  final double top;
  final double bottom;
  final Color front;
  final Color back;
  final Color grid;
  final Color label;

  static const _center = 0.55;
  static const _spread = 0.24;

  /// Hill height (0..1) at x (0..1).
  static double heightAt(double x) =>
      exp(-pow((x - _center) / _spread, 2).toDouble());

  /// Where on the left slope the hill has this height (0..1).
  static double slopeX(double frac) {
    if (frac >= 1) return _center;
    if (frac <= 0.02) return 0.08;
    return _center - _spread * sqrt(-log(frac));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final range = bottom - top;
    final dash = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [0, 8, 16]) {
      final y = bottom - v / _maxScore * range;
      for (double x = 28; x < w - 8; x += 9) {
        canvas.drawLine(Offset(x, y), Offset(x + 3, y), dash);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: '$v',
          style: TextStyle(fontSize: 11, color: label),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, y - tp.height / 2));
    }

    Path shape(double scale, double shift) {
      final p = Path()..moveTo(0, size.height);
      for (double x = 0; x <= 1.0001; x += 0.02) {
        final hgt = heightAt(x - shift) * scale;
        p.lineTo(x * w, bottom - hgt * range);
      }
      return p
        ..lineTo(w, size.height)
        ..close();
    }

    canvas.drawPath(shape(1, 0), Paint()..color = front);
    canvas.drawPath(
      shape(0.45, -0.12),
      Paint()..color = back.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_HillPainter old) =>
      old.front != front || old.grid != grid;
}

/// Before → after line, drawn from the "before" dot to the "after" dot.
/// Down means calmer.
class StressPathChart extends StatelessWidget {
  const StressPathChart({
    super.key,
    required this.before,
    required this.after,
    this.height = 230,
  });

  final int before;
  final int after;
  final double height;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final dark = context.isDarkMode;
    final still = MediaQuery.disableAnimationsOf(context);
    final afterColor = after < before
        ? const Color(0xFF38B289)
        : after == before
        ? eco.textSecondary
        : _worse;
    return Semantics(
      label: 'Stress score before $before, after $after, out of $_maxScore',
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Container(
            height: height,
            color: dark ? const Color(0xFF132219) : const Color(0xFFEAF6EE),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 1500),
              curve: Curves.easeInOutCubic,
              builder: (context, t, _) => CustomPaint(
                size: Size.infinite,
                painter: _PathPainter(
                  before: before,
                  after: after,
                  progress: t,
                  line: eco.accent,
                  afterColor: afterColor,
                  ground: dark
                      ? const Color(0xFF1D3A2A)
                      : const Color(0xFFCFE7D6),
                  grid: eco.cardBorder,
                  text: eco.textPrimary,
                  muted: eco.textTertiary,
                  dotRing: eco.surface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PathPainter extends CustomPainter {
  _PathPainter({
    required this.before,
    required this.after,
    required this.progress,
    required this.line,
    required this.afterColor,
    required this.ground,
    required this.grid,
    required this.text,
    required this.muted,
    required this.dotRing,
  });

  final int before;
  final int after;
  final double progress;
  final Color line;
  final Color afterColor;
  final Color ground;
  final Color grid;
  final Color text;
  final Color muted;
  final Color dotRing;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const top = 34.0;
    final bottom = h - 34;
    double y(int v) => bottom - v / _maxScore * (bottom - top);

    canvas.drawPath(
      Path()
        ..moveTo(0, h)
        ..lineTo(0, h * 0.82)
        ..cubicTo(w * 0.22, h * 0.7, w * 0.42, h * 0.86, w * 0.64, h * 0.8)
        ..cubicTo(w * 0.8, h * 0.76, w * 0.92, h * 0.78, w, h * 0.79)
        ..lineTo(w, h)
        ..close(),
      Paint()..color = ground,
    );

    final dash = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [0, 8, 16]) {
      for (double x = 20; x < w - 16; x += 9) {
        canvas.drawLine(Offset(x, y(v)), Offset(x + 3, y(v)), dash);
      }
      _label(canvas, '$v', Offset(20, y(v) - 15), muted, 10, FontWeight.w400);
    }

    final a = Offset(52, y(before));
    final b = Offset(w - 30, y(after));
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx + (b.dx - a.dx) * 0.35, a.dy, a.dx + (b.dx - a.dx) * 0.55,
          b.dy, b.dx, b.dy);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = line
        ..strokeWidth = 5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    final ring = Paint()..color = dotRing;
    canvas.drawCircle(a, 12, ring);
    canvas.drawCircle(a, 9, Paint()..color = _before);
    _label(canvas, 'Before $before', a + const Offset(-12, -32), text, 13,
        FontWeight.w800);

    if (progress > 0.92) {
      final pop = ((progress - 0.92) / 0.08).clamp(0.0, 1.0);
      canvas.drawCircle(b, 13 * pop, ring);
      canvas.drawCircle(b, 10 * pop, Paint()..color = afterColor);
      final label = 'After $after';
      final tp = _painter(label, text, 13, FontWeight.w800);
      tp.paint(canvas, b + Offset(-tp.width + 10, after > before ? 16 : -34));
    }
  }

  TextPainter _painter(String s, Color c, double size, FontWeight weight) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(color: c, fontSize: size, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void _label(
    Canvas canvas,
    String s,
    Offset at,
    Color c,
    double size,
    FontWeight weight,
  ) => _painter(s, c, size, weight).paint(canvas, at);

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.progress != progress || old.line != line || old.before != before;
}
