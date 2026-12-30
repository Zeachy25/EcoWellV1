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

/// "Your stress over time". Scores are grouped into one dot per day (per
/// week on long ranges) using that day's average, so a visit's before and
/// after scores and several checks on one day don't pile up. Every day has
/// a light vertical line and its date underneath; visit days keep a green
/// dashed line and a dark green dot. Lower on the chart = less stress.
class StressLineChart extends StatelessWidget {
  const StressLineChart({
    super.key,
    required this.points,
    required this.visitDays,
    required this.range,
    this.height = 206,
  });

  final List<StressPoint> points;
  final Set<DateTime> visitDays;
  final Duration range;
  final double height;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Whole days from [a] to [b] (both midnight), safe across DST changes.
  static int _daysBetween(DateTime a, DateTime b) =>
      (b.difference(a).inHours / 24).round();

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final now = DateTime.now();
    final today = _day(now);

    // Longer than a month: one slot per week (weeks start Monday),
    // otherwise one slot per day, ending today.
    final weekly = range > const Duration(days: 31);
    final slotCount = weekly ? (range.inDays / 7).ceil() : range.inDays;
    final slotDays = weekly ? 7 : 1;
    final thisSlot = weekly
        ? today.subtract(Duration(days: today.weekday - 1))
        : today;
    final firstSlot = DateTime(
      thisSlot.year,
      thisSlot.month,
      thisSlot.day - slotDays * (slotCount - 1),
    );
    final slotDates = [
      for (var i = 0; i < slotCount; i++)
        DateTime(firstSlot.year, firstSlot.month, firstSlot.day + slotDays * i),
    ];
    int? slotOf(DateTime t) {
      final days = _daysBetween(firstSlot, _day(t));
      if (days < 0) return null;
      final i = days ~/ slotDays;
      return i < slotCount ? i : null;
    }

    // Group the scores per slot.
    final groups = <int, List<StressPoint>>{};
    final shown = <StressPoint>[];
    for (final p in points) {
      final i = slotOf(p.at);
      if (i == null || p.at.isAfter(now)) continue;
      shown.add(p);
      groups.putIfAbsent(i, () => []).add(p);
    }
    shown.sort((a, b) => a.at.compareTo(b.at));
    final slots = groups.keys.toList()..sort();
    final dots = [
      for (final i in slots)
        _Dot(
          slot: i,
          score:
              groups[i]!.map((p) => p.score).reduce((a, b) => a + b) /
              groups[i]!.length,
          visit: groups[i]!.any((p) => p.kind != StressPointKind.check),
        ),
    ];

    final visitSlots = <int>{
      for (final d in visitDays)
        if (slotOf(d) case final i?) i,
      for (final d in dots)
        if (d.visit) d.slot,
    };

    return Semantics(
      label: shown.isEmpty
          ? 'No stress checks in this period'
          : '${shown.length} scores from ${formatShortDate(firstSlot)} to '
                'today. Latest ${shown.last.score}, '
                '${StressLevel.of(shown.last.score).label}.',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _LinePainter(
            dots: dots,
            slotDates: slotDates,
            visitSlots: visitSlots,
            weekly: weekly,
            // A date every day on 2 weeks, every 5 days on Month,
            // every 4 weeks on All; always one on the last slot.
            labelEvery: weekly ? 4 : (slotCount > 14 ? 5 : 1),
            latestScore: shown.isEmpty ? null : shown.last.score,
            grid: eco.cardBorder,
            label: eco.textTertiary,
            month: eco.textSecondary,
            ink: eco.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// One dot on the chart: the average score of one day (or week).
class _Dot {
  const _Dot({required this.slot, required this.score, required this.visit});

  final int slot;
  final double score;
  final bool visit;
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.dots,
    required this.slotDates,
    required this.visitSlots,
    required this.weekly,
    required this.labelEvery,
    required this.latestScore,
    required this.grid,
    required this.label,
    required this.month,
    required this.ink,
  });

  final List<_Dot> dots;

  /// The first day of every slot, oldest first; the last one is today
  /// (or this week).
  final List<DateTime> slotDates;
  final Set<int> visitSlots;
  final bool weekly;
  final int labelEvery;

  /// The newest real score, shown in the bubble (dots are averages).
  final int? latestScore;
  final Color grid;
  final Color label;
  final Color month;
  final Color ink;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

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
    // and two lines of dates (day, then month) underneath.
    const left = 26.0, right = 8.0, top = 26.0, bottom = 36.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    final n = slotDates.length;
    double x(int slot) => left + (slot + 0.5) * (w / n);
    double y(num s) => top + h - (s / 16) * h;
    bool labelled(int i) => (n - 1 - i) % labelEvery == 0;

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

    // A line on every day (week). Dated ones a bit stronger; visit days
    // green and dashed.
    final dayPaint = Paint()
      ..color = grid.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final datedPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final visitPaint = Paint()
      ..color = _forest.withValues(alpha: 0.45)
      ..strokeWidth = 1.3;
    for (var i = 0; i < n; i++) {
      final dx = x(i);
      if (visitSlots.contains(i)) {
        for (var yy = top; yy < top + h; yy += 7) {
          canvas.drawLine(Offset(dx, yy), Offset(dx, yy + 3), visitPaint);
        }
      } else {
        canvas.drawLine(
          Offset(dx, top),
          Offset(dx, top + h),
          labelled(i) ? datedPaint : dayPaint,
        );
      }
    }

    if (dots.isNotEmpty) {
      if (dots.length > 1) {
        final line = Path()..moveTo(x(dots.first.slot), y(dots.first.score));
        for (final d in dots.skip(1)) {
          line.lineTo(x(d.slot), y(d.score));
        }
        final fill = Path.from(line)
          ..lineTo(x(dots.last.slot), top + h)
          ..lineTo(x(dots.first.slot), top + h)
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
      for (final d in dots) {
        final c = Offset(x(d.slot), y(d.score));
        canvas.drawCircle(c, d.visit ? 7 : 6.5, Paint()..color = Colors.white);
        canvas.drawCircle(
          c,
          d.visit ? 5.5 : 5,
          Paint()..color = d.visit ? _forest : stressColor(d.score.round()),
        );
      }

      // Bubble with the latest score.
      final last = dots.last;
      final c = Offset(x(last.slot), y(last.score));
      final t = _tp(
        '${latestScore ?? last.score.round()}',
        12,
        Colors.white,
        weight: FontWeight.w800,
      );
      final bw = t.width + 14, bh = t.height + 6;
      final bx = (c.dx - bw / 2).clamp(left, left + w - bw);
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

    // Base line, then the dates: day number, and the month under the first
    // date and wherever the month changes. The last one is Today (Now).
    canvas.drawLine(
      Offset(left, top + h),
      Offset(left + w, top + h),
      Paint()
        ..color = grid
        ..strokeWidth = 1.2,
    );
    void centered(TextPainter t, double cx, double ty) {
      final tx = (cx - t.width / 2).clamp(0.0, size.width - t.width);
      t.paint(canvas, Offset(tx, ty));
    }

    int? lastMonth;
    for (var i = 0; i < n; i++) {
      if (!labelled(i)) continue;
      final d = slotDates[i];
      final isLast = i == n - 1;
      final dx = x(i);
      final day = _tp(
        weekly && isLast ? 'Now' : '${d.day}',
        10,
        isLast ? ink : label,
        weight: isLast ? FontWeight.w700 : null,
      );
      centered(day, dx, top + h + 4);
      String? under;
      if (d.month != lastMonth) under = _months[d.month - 1];
      lastMonth = d.month;
      if (isLast && !weekly) under = 'Today';
      if (under != null) {
        centered(
          _tp(under, 9.5, month, weight: FontWeight.w700),
          dx,
          top + h + 4 + day.height,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.dots != dots ||
      old.slotDates.length != slotDates.length ||
      old.slotDates.first != slotDates.first ||
      old.visitSlots != visitSlots ||
      old.latestScore != latestScore ||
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