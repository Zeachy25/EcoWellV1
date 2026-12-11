import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../visit/domain/stress_band.dart';
import '../domain/stress_models.dart';

const _mint = Color(0xFF38B289);
const _forest = Color(0xFF227B4E);
const _amber = Color(0xFFE9A23A);
const _coral = Color(0xFFD9734E);

/// Ring colour for a score: calm green, amber, then coral when heavy.
Color stressColor(int score) => score >= heavyScore
    ? _coral
    : score >= 7
    ? _amber
    : _mint;

/// The score in a ring with its meaning under it ("7 · Moderate stress"),
/// without "out of 16".
class StressScoreRing extends StatelessWidget {
  const StressScoreRing({super.key, required this.score, this.size = 170});

  final int score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Semantics(
      label:
          'Stress score $score, ${StressLevel.of(score).label}. '
          'Lower means less stress.',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(
            fraction: score / 16,
            color: stressColor(score),
            track: eco.cardBorder,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$score',
                  style: TextStyle(
                    fontSize: size * 0.26,
                    fontWeight: FontWeight.w800,
                    color: eco.textPrimary,
                  ),
                ),
                Text(
                  StressLevel.of(score).label,
                  style: TextStyle(
                    fontSize: size * 0.08,
                    fontWeight: FontWeight.w700,
                    color: eco.textSecondary,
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

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.08;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.02, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}

/// Small line of the last few checks (oldest left); the newest dot in the
/// score's colour.
class StressSparkline extends StatelessWidget {
  const StressSparkline({
    super.key,
    required this.scores,
    this.height = 56,
    this.color = _mint,
  });

  /// Oldest first.
  final List<int> scores;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _SparkPainter(scores, color)),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.scores, this.color);

  final List<int> scores;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (scores.isEmpty) return;
    const pad = 8.0;
    Offset at(int i) {
      final x = scores.length == 1
          ? size.width / 2
          : pad + i * (size.width - pad * 2) / (scores.length - 1);
      final y = size.height - pad - (scores[i] / 16) * (size.height - pad * 2);
      return Offset(x, y);
    }

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < scores.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < scores.length; i++) {
      final last = i == scores.length - 1;
      canvas.drawCircle(
        at(i),
        last ? 5 : 3.5,
        Paint()..color = last ? stressColor(scores[i]) : color,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.scores != scores || old.color != color;
}

/// "Your stress over time": every score in [range] up to today, visit days
/// as dashed lines and darker dots. Lower on the chart = less stress.
class StressLineChart extends StatelessWidget {
  const StressLineChart({
    super.key,
    required this.points,
    required this.visitDays,
    required this.range,
    this.height = 190,
  });

  final List<StressPoint> points;
  final Set<DateTime> visitDays;
  final Duration range;
  final double height;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final now = DateTime.now();
    final start = now.subtract(range);
    final shown = [
      for (final p in points)
        if (!p.at.isBefore(start)) p,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final days = {
      for (final d in visitDays)
        if (!d.isBefore(DateTime(start.year, start.month, start.day))) d,
    };

    return Semantics(
      label: shown.isEmpty
          ? 'No stress checks in this period'
          : '${shown.length} scores from ${formatShortDate(start)} to today. '
                'Latest ${shown.last.score}, '
                '${StressLevel.of(shown.last.score).label}.',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _LinePainter(
            points: shown,
            visitDays: days,
            start: start,
            end: now,
            grid: eco.cardBorder,
            label: eco.textTertiary,
            ink: eco.textPrimary,
            startText: formatShortDate(start),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.visitDays,
    required this.start,
    required this.end,
    required this.grid,
    required this.label,
    required this.ink,
    required this.startText,
  });

  final List<StressPoint> points;
  final Set<DateTime> visitDays;
  final DateTime start;
  final DateTime end;
  final Color grid;
  final Color label;
  final Color ink;
  final String startText;

  TextPainter _tp(String s, double size, Color c, {FontWeight? weight}) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(fontSize: size, color: c, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    // Room for the score scale on the left, the latest-score bubble on top
    // and the dates underneath; points never sit on the edges.
    const left = 26.0, right = 18.0, top = 26.0, bottom = 24.0;
    const inset = 10.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    final span = end.difference(start).inMinutes.clamp(1, 1 << 30).toDouble();
    double x(DateTime t) =>
        left +
        inset +
        (t.difference(start).inMinutes / span).clamp(0.0, 1.0) *
            (w - inset * 2);
    double y(num s) => top + h - (s / 16) * h;

    // Heavy zone (12 and up), softly tinted.
    canvas.drawRect(
      Rect.fromLTRB(left, y(16), left + w, y(heavyScore)),
      Paint()..color = _coral.withValues(alpha: 0.07),
    );

    // Score scale: 0, 4, 8, 12, 16.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in const [0, 4, 8, 12, 16]) {
      final yy = y(v);
      canvas.drawLine(Offset(left, yy), Offset(left + w, yy), gridPaint);
      final t = _tp('$v', 10.5, label);
      t.paint(canvas, Offset(left - 6 - t.width, yy - t.height / 2));
    }

    // Visit days.
    final dash = Paint()
      ..color = _forest.withValues(alpha: 0.35)
      ..strokeWidth = 1.2;
    for (final d in visitDays) {
      final dx = x(d.add(const Duration(hours: 12)));
      for (var yy = top; yy < top + h; yy += 7) {
        canvas.drawLine(Offset(dx, yy), Offset(dx, yy + 3.5), dash);
      }
    }

    if (points.isNotEmpty) {
      if (points.length > 1) {
        final line = Path()..moveTo(x(points.first.at), y(points.first.score));
        for (final p in points.skip(1)) {
          line.lineTo(x(p.at), y(p.score));
        }
        final fill = Path.from(line)
          ..lineTo(x(points.last.at), top + h)
          ..lineTo(x(points.first.at), top + h)
          ..close();
        canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _mint.withValues(alpha: 0.28),
                _mint.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromLTWH(left, top, w, h)),
        );
        canvas.drawPath(
          line,
          Paint()
            ..color = _mint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      for (final p in points) {
        final visit = p.kind != StressPointKind.check;
        final c = Offset(x(p.at), y(p.score));
        canvas.drawCircle(c, visit ? 7 : 6.5, Paint()..color = Colors.white);
        canvas.drawCircle(
          c,
          visit ? 5.5 : 5,
          Paint()..color = visit ? _forest : stressColor(p.score),
        );
      }

      // Bubble with the latest score.
      final last = points.last;
      final c = Offset(x(last.at), y(last.score));
      final t = _tp(
        '${last.score}',
        12,
        Colors.white,
        weight: FontWeight.w800,
      );
      final bw = t.width + 14, bh = t.height + 6;
      var bx = c.dx - bw / 2;
      bx = bx.clamp(left, left + w - bw);
      final by = c.dy - 12 - bh;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bx, by, bw, bh),
          const Radius.circular(9),
        ),
        Paint()..color = ink,
      );
      t.paint(canvas, Offset(bx + 7, by + 3));
    }

    // Dates under the chart.
    final a = _tp(startText, 11, label);
    a.paint(canvas, Offset(left, size.height - a.height));
    final b = _tp('Today', 11, label);
    b.paint(canvas, Offset(left + w - b.width, size.height - b.height));
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points != points ||
      old.visitDays != visitDays ||
      old.start != start ||
      old.grid != grid ||
      old.ink != ink;
}

/// Legend under the chart.
class StressChartLegend extends StatelessWidget {
  const StressChartLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: context.eco.textSecondary);
    Widget dot(Color c, double s) => Container(
      width: s,
      height: s,
      margin: const EdgeInsets.only(right: 5),
      decoration: BoxDecoration(shape: BoxShape.circle, color: c),
    );
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      alignment: WrapAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot(_mint, 9), Text('Stress check', style: style)],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot(_forest, 10), Text('Visit', style: style)],
        ),
        Text('Lower = less stress', style: style),
      ],
    );
  }
}
