import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../stress/domain/stress_models.dart';
import '../../visit/domain/stress_band.dart';

/// One finished visit in the PDF summary.
class VisitExportRow {
  const VisitExportRow({
    required this.placeName,
    required this.start,
    required this.preScore,
    required this.postScore,
    this.end,
    this.quietRating,
  });

  final String placeName;
  final DateTime start;
  final DateTime? end;
  final int preScore;
  final int postScore;
  final int? quietRating;

  int get reduction => preScore - postScore;

  int? get minutes => end?.difference(start).inMinutes;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

String _short(DateTime d) => '${_months[d.month - 1]} ${d.day}';

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String _signed(int n) => n > 0 ? '+$n' : '$n';

// ---- look (Design F: aurora, indigo and teal) -------------------------------

abstract final class _C {
  static final ink = PdfColor.fromHex('#0F172A');
  static final muted = PdfColor.fromHex('#475569');
  static final indigo = PdfColor.fromHex('#4F46E5');
  static final indigoDark = PdfColor.fromHex('#4338CA');
  static final teal = PdfColor.fromHex('#0F9E8E');
  static final page = PdfColor.fromHex('#F3F6FF');
  static final border = PdfColor.fromHex('#DDE3F5');
  static final track = PdfColor.fromHex('#E2E8F0');
  static final zone = PdfColor.fromHex('#FDEBDD');
  static final zoneText = PdfColor.fromHex('#9A3412');
  static final slate = PdfColor.fromHex('#64748B');
  static final warn = PdfColor.fromHex('#B45309');
  static final mint = PdfColor.fromHex('#E6F7F3');
  static final chip = PdfColor.fromHex('#EEF2FF');
}

/// Indigo when stress went down, grey for no change, amber when it went up.
PdfColor _resultColor(int reduction) => reduction > 0
    ? _C.indigo
    : reduction == 0
    ? _C.slate
    : _C.warn;

pw.Widget _card({
  required pw.Widget child,
  pw.EdgeInsets padding = const pw.EdgeInsets.all(16),
  double radius = 14,
}) => pw.Container(
  padding: padding,
  decoration: pw.BoxDecoration(
    color: PdfColors.white,
    borderRadius: pw.BorderRadius.all(pw.Radius.circular(radius)),
    border: pw.Border.all(color: _C.border, width: 0.8),
  ),
  child: child,
);

pw.Widget _text(
  String s, {
  double size = 10,
  bool bold = false,
  PdfColor? color,
  pw.TextAlign? align,
  double? letterSpacing,
}) => pw.Text(
  s,
  textAlign: align,
  style: pw.TextStyle(
    fontSize: size,
    fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    color: color ?? _C.ink,
    letterSpacing: letterSpacing,
  ),
);

pw.Widget _pill(String label, PdfColor color) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 3),
  decoration: pw.BoxDecoration(
    color: color,
    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
  ),
  child: _text(label, size: 8, bold: true, color: PdfColors.white),
);

pw.Widget _statCard(String label, String value) => pw.SizedBox(
  height: 54,
  child: _card(
    padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    radius: 12,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisAlignment: pw.MainAxisAlignment.center,
      children: [
        _text(label, size: 8.5, color: _C.muted),
        pw.SizedBox(height: 2),
        _text(value, size: 17, bold: true),
      ],
    ),
  ),
);

/// A ring that is [fraction] full, with [center] and [caption] inside.
pw.Widget _ring(double fraction, String center, String caption) {
  const size = 78.0;
  return pw.SizedBox(
    width: size,
    height: size,
    child: pw.Stack(
      alignment: pw.Alignment.center,
      children: [
        pw.CustomPaint(
          size: const PdfPoint(size, size),
          painter: (canvas, s) {
            const stroke = 9.0;
            const c = size / 2;
            const r = c - stroke / 2;
            canvas
              ..setLineWidth(stroke)
              ..setStrokeColor(_C.track)
              ..drawEllipse(c, c, r, r)
              ..strokePath();
            final f = fraction.clamp(0.0, 1.0);
            if (f <= 0) return;
            canvas
              ..setStrokeColor(_C.teal)
              ..setLineCap(PdfLineCap.round)
              ..setLineJoin(PdfLineJoin.round);
            final sweep = f * 2 * math.pi;
            final steps = math.max(2, (sweep / (math.pi / 60)).ceil());
            for (var i = 0; i <= steps; i++) {
              // Clockwise from the top (the PDF's y axis points up).
              final a = math.pi / 2 - sweep * i / steps;
              final x = c + r * math.cos(a);
              final y = c + r * math.sin(a);
              if (i == 0) {
                canvas.moveTo(x, y);
              } else {
                canvas.lineTo(x, y);
              }
            }
            canvas.strokePath();
          },
        ),
        pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            _text(center, size: 15, bold: true),
            _text(caption, size: 7.5, color: _C.muted),
          ],
        ),
      ],
    ),
  );
}

/// The 0 to 16 bar of a visit: the stretch between the Before and After
/// scores is filled, Before is a ring and After a dot.
pw.Widget _scoreTrack(int before, int after) {
  const w = 190.0;
  const h = 14.0;
  return pw.CustomPaint(
    size: const PdfPoint(w, h),
    painter: (canvas, s) {
      double x(int v) => 6 + (v / 16) * (w - 12);
      const cy = h / 2;
      canvas
        ..setFillColor(_C.track)
        ..drawRRect(0, cy - 4, w, 8, 4, 4)
        ..fillPath();
      final lo = x(math.min(before, after));
      final hi = x(math.max(before, after));
      if (hi - lo > 0.5) {
        canvas
          ..setFillColor(_C.indigo)
          ..drawRRect(lo, cy - 4, hi - lo, 8, 4, 4)
          ..fillPath();
      }
      canvas
        ..setFillColor(PdfColors.white)
        ..setStrokeColor(_C.indigo)
        ..setLineWidth(1.6)
        ..drawEllipse(x(before), cy, 4, 4)
        ..fillAndStrokePath();
      canvas
        ..setFillColor(_C.teal)
        ..setStrokeColor(PdfColors.white)
        ..setLineWidth(1.2)
        ..drawEllipse(x(after), cy, 5, 5)
        ..fillAndStrokePath();
    },
  );
}

pw.Widget _quietDots(int rating) => pw.Row(
  mainAxisSize: pw.MainAxisSize.min,
  children: [
    for (var i = 0; i < 5; i++)
      pw.Container(
        width: 5,
        height: 5,
        margin: const pw.EdgeInsets.only(right: 2.5),
        decoration: pw.BoxDecoration(
          shape: pw.BoxShape.circle,
          color: i < rating ? _C.indigo : _C.track,
        ),
      ),
  ],
);

pw.Widget _visitCard(VisitExportRow v) {
  final band = StressBand.of(v.reduction);
  final color = _resultColor(v.reduction);
  final mins = v.minutes;
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    child: _card(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 14,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Container(
            width: 38,
            height: 38,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              color: color,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
            ),
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                _text(
                  '${v.start.day}',
                  size: 14,
                  bold: true,
                  color: PdfColors.white,
                ),
                _text(
                  _months[v.start.month - 1].toUpperCase(),
                  size: 6.5,
                  bold: true,
                  color: PdfColors.white,
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text(v.placeName, size: 11.5, bold: true),
                pw.SizedBox(height: 2),
                _text(
                  '${_time(v.start)}${mins == null ? '' : ' | $mins min'}',
                  size: 8.5,
                  color: _C.muted,
                ),
                pw.SizedBox(height: 6),
                _pill('${_signed(v.reduction)}  ${band.label}', color),
              ],
            ),
          ),
          pw.SizedBox(width: 10),
          pw.SizedBox(
            width: 190,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _scoreTrack(v.preScore, v.postScore),
                pw.SizedBox(height: 3),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    _text('0 low', size: 7, color: _C.muted),
                    _text(
                      'Before ${v.preScore}, after ${v.postScore}',
                      size: 7.5,
                      color: _C.muted,
                    ),
                    _text('16 high', size: 7, color: _C.muted),
                  ],
                ),
                if (v.quietRating != null) ...[
                  pw.SizedBox(height: 6),
                  pw.Row(
                    children: [
                      _quietDots(v.quietRating!),
                      pw.SizedBox(width: 6),
                      _text(
                        'Quiet ${v.quietRating}/5',
                        size: 8,
                        color: _C.muted,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ---- "Your stress over time" -------------------------------------------------

class _Pt {
  const _Pt(this.at, this.score, this.kind);
  final DateTime at;
  final int score;
  final StressPointKind kind;
}

pw.Widget _legendItem(pw.Widget mark, String label) => pw.Row(
  mainAxisSize: pw.MainAxisSize.min,
  children: [
    mark,
    pw.SizedBox(width: 4),
    _text(label, size: 8, color: _C.muted),
    pw.SizedBox(width: 12),
  ],
);

pw.Widget _legend() {
  pw.Widget dot(PdfColor fill, {PdfColor? ring, double size = 7}) =>
      pw.Container(
        width: size,
        height: size,
        decoration: pw.BoxDecoration(
          shape: pw.BoxShape.circle,
          color: fill,
          border: ring == null ? null : pw.Border.all(color: ring, width: 1.4),
        ),
      );
  return pw.Row(
    children: [
      _legendItem(dot(_C.indigo), 'Stress check'),
      _legendItem(dot(PdfColors.white, ring: _C.teal), 'Before visit'),
      _legendItem(dot(_C.teal, size: 8), 'After visit'),
      _legendItem(
        pw.CustomPaint(
          size: const PdfPoint(14, 6),
          painter: (canvas, s) {
            canvas
              ..setStrokeColor(_C.teal)
              ..setLineWidth(1)
              ..setLineDashPattern([2.5, 2.5])
              ..moveTo(0, 3)
              ..lineTo(14, 3)
              ..strokePath();
          },
        ),
        'Visit day',
      ),
    ],
  );
}

/// Line chart of every score from [start] to [end] (0 to 16, lower is less
/// stress): the 12-and-up zone tinted, visit days dashed, the latest score in
/// a bubble. Drawn straight into the PDF, so it stays sharp.
pw.Widget _stressChart({
  required List<_Pt> points,
  required List<DateTime> visitTimes,
  required DateTime start,
  required DateTime end,
}) {
  const w = 478.0;
  const h = 176.0;
  const left = 24.0;
  const right = w - 12;
  const top = 24.0;
  const bottom = h - 20;
  const inset = 8.0;
  final span = math.max(1, end.difference(start).inMinutes).toDouble();

  // Top-left based positions; the painter flips y for the PDF.
  double xOf(DateTime t) =>
      left +
      inset +
      (t.difference(start).inMinutes / span).clamp(0.0, 1.0) *
          (right - left - inset * 2);
  double yOf(num s) => bottom - (s / 16) * (bottom - top);

  final line = [
    for (final p in points) PdfPoint(xOf(p.at), yOf(p.score)),
  ];
  final dense = points.length > 40;
  final last = points.last;

  final labelStyle = pw.TextStyle(fontSize: 7.5, color: _C.muted);
  final startLabel = start.year == end.year
      ? _short(start)
      : '${_short(start)}, ${start.year}';
  final endLabel = start.year == end.year
      ? _short(end)
      : '${_short(end)}, ${end.year}';
  final mid = start.add(Duration(minutes: (span / 2).round()));

  return pw.SizedBox(
    width: w,
    height: h,
    child: pw.Stack(
      children: [
        pw.CustomPaint(
          size: const PdfPoint(w, h),
          painter: (canvas, s) {
            double fy(double y) => h - y;

            // The zone from 12 up.
            canvas
              ..setFillColor(_C.zone)
              ..drawRect(left, fy(yOf(12)), right - left, yOf(12) - yOf(16))
              ..fillPath();

            // Grid: 0, 4, 8, 12, 16.
            canvas
              ..setStrokeColor(_C.border)
              ..setLineWidth(0.6);
            for (final v in const [0, 4, 8, 12, 16]) {
              canvas
                ..moveTo(left, fy(yOf(v)))
                ..lineTo(right, fy(yOf(v)))
                ..strokePath();
            }

            // Visit days, dashed.
            canvas
              ..setStrokeColor(_C.teal)
              ..setLineWidth(1)
              ..setLineDashPattern([3, 3]);
            for (final t in visitTimes) {
              final x = xOf(t);
              canvas
                ..moveTo(x, fy(top))
                ..lineTo(x, fy(bottom))
                ..strokePath();
            }
            canvas.setLineDashPattern();

            // The line.
            canvas
              ..setStrokeColor(_C.indigo)
              ..setLineWidth(1.8)
              ..setLineCap(PdfLineCap.round)
              ..setLineJoin(PdfLineJoin.round);
            for (var i = 0; i < line.length; i++) {
              if (i == 0) {
                canvas.moveTo(line[i].x, fy(line[i].y));
              } else {
                canvas.lineTo(line[i].x, fy(line[i].y));
              }
            }
            canvas.strokePath();

            // Dots: checks, then before (ring) and after (filled) of visits.
            final r = dense ? 2.0 : 3.2;
            for (var i = 0; i < points.length; i++) {
              final p = points[i];
              final x = line[i].x;
              final y = fy(line[i].y);
              switch (p.kind) {
                case StressPointKind.check:
                  canvas
                    ..setFillColor(_C.indigo)
                    ..drawEllipse(x, y, r, r)
                    ..fillPath();
                case StressPointKind.beforeVisit:
                  canvas
                    ..setFillColor(PdfColors.white)
                    ..setStrokeColor(_C.teal)
                    ..setLineWidth(1.4)
                    ..drawEllipse(x, y, r + 0.6, r + 0.6)
                    ..fillAndStrokePath();
                case StressPointKind.afterVisit:
                  canvas
                    ..setFillColor(_C.teal)
                    ..setStrokeColor(PdfColors.white)
                    ..setLineWidth(1)
                    ..drawEllipse(x, y, r + 1.2, r + 1.2)
                    ..fillAndStrokePath();
              }
            }
          },
        ),
        for (final v in const [0, 4, 8, 12, 16])
          pw.Positioned(
            left: 0,
            top: yOf(v) - 4.5,
            child: pw.SizedBox(
              width: left - 6,
              child: pw.Text('$v', textAlign: pw.TextAlign.right, style: labelStyle),
            ),
          ),
        pw.Positioned(
          right: 16,
          top: top + 2,
          child: _text('12 and up', size: 7, color: _C.zoneText),
        ),
        pw.Positioned(
          left: left,
          top: bottom + 7,
          child: pw.Text(startLabel, style: labelStyle),
        ),
        pw.Positioned(
          left: (left + right) / 2 - 25,
          top: bottom + 7,
          child: pw.SizedBox(
            width: 50,
            child: pw.Text(
              _short(mid),
              textAlign: pw.TextAlign.center,
              style: labelStyle,
            ),
          ),
        ),
        pw.Positioned(
          right: 12,
          top: bottom + 7,
          child: pw.Text(endLabel, style: labelStyle),
        ),
        pw.Positioned(
          left: math.min(xOf(last.at) - 10, w - 24),
          top: math.max(0.0, yOf(last.score) - 22),
          child: pw.Container(
            width: 20,
            height: 13,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              color: _C.ink,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6.5)),
            ),
            child: _text(
              '${last.score}',
              size: 7.5,
              bold: true,
              color: PdfColors.white,
            ),
          ),
        ),
      ],
    ),
  );
}

pw.Widget _stressSection({
  required List<StressCheck> checks,
  required List<VisitExportRow> visits,
  required DateTime start,
  required DateTime end,
  required String rangeLabel,
}) {
  final inRange = [
    for (final c in checks)
      if (!c.at.isBefore(start) && !c.at.isAfter(end)) c,
  ];
  final points = <_Pt>[
    for (final c in inRange) _Pt(c.at, c.total, StressPointKind.check),
    for (final v in visits) ...[
      _Pt(v.start, v.preScore, StressPointKind.beforeVisit),
      if (v.end != null) _Pt(v.end!, v.postScore, StressPointKind.afterVisit),
    ],
  ]..sort((a, b) => a.at.compareTo(b.at));

  final visitDays = {
    for (final v in visits) DateTime(v.start.year, v.start.month, v.start.day),
  };
  final gap = visitDayGap(inRange, visitDays);
  final String insight;
  if (gap != null && gap.round() >= 1) {
    final n = gap.round();
    insight =
        'On visit days your stress was $n ${n == 1 ? 'point' : 'points'} lower.';
  } else if (gap != null && gap.round() <= -1) {
    final n = (-gap).round();
    insight =
        'On visit days your stress was $n ${n == 1 ? 'point' : 'points'} higher.';
  } else if (gap != null) {
    insight = 'On visit days your stress was about the same.';
  } else {
    insight =
        'Check on a few visit days and other days to see if nature helps you.';
  }

  final latest = inRange.isEmpty
      ? null
      : (inRange.toList()..sort((a, b) => b.at.compareTo(a.at))).first;

  return _card(
    padding: const pw.EdgeInsets.fromLTRB(18, 16, 18, 14),
    radius: 16,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text('Your stress over time', size: 15, bold: true),
                  pw.SizedBox(height: 2),
                  _text(
                    'From your quick stress checks and visits. Lower on the '
                    'chart means less stress.',
                    size: 8.5,
                    color: _C.muted,
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: pw.BoxDecoration(
                color: _C.chip,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
              ),
              child: _text(
                rangeLabel,
                size: 8.5,
                bold: true,
                color: PdfColor.fromHex('#3730A3'),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        if (points.length < 2)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 26),
            alignment: pw.Alignment.center,
            child: _text(
              points.isEmpty
                  ? 'No stress scores in this period yet.'
                  : 'One score so far. Check your stress again to see your '
                        'line.',
              size: 9.5,
              color: _C.muted,
            ),
          )
        else ...[
          _stressChart(
            points: points,
            visitTimes: [for (final v in visits) v.start],
            start: start,
            end: end,
          ),
          pw.SizedBox(height: 8),
          _legend(),
        ],
        pw.SizedBox(height: 10),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: pw.BoxDecoration(
            color: _C.mint,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: _text(insight, size: 10, color: _C.ink),
        ),
        if (latest != null) ...[
          pw.SizedBox(height: 8),
          pw.Center(
            child: _text(
              'Last check: ${latest.total} · '
              '${StressLevel.of(latest.total).label}, '
              '${_date(latest.at)} at ${_time(latest.at)}',
              size: 8.5,
              color: _C.muted,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Builds the "EcoWell wellness summary" PDF on the phone (nothing is
/// uploaded). Page 1: the numbers (average Stress Reduction Score, visits,
/// streak) and "Your stress over time" from the quick stress checks and
/// visits. Page 2 on: every visit with its before and after PSS-4 scores,
/// Table 2 label and quiet rating, then how to read it.
///
/// [from] is the start of the chosen period (null for all time); [checks]
/// are the user's stress checks, newest first.
Future<Uint8List> buildVisitSummaryPdf({
  required String userName,
  required String rangeLabel,
  required List<VisitExportRow> visits,
  required int streakCount,
  required DateTime generatedAt,
  List<StressCheck> checks = const [],
  DateTime? from,
}) {
  final doc = pw.Document(title: 'EcoWell wellness summary', author: 'EcoWell');
  final avg = visits.isEmpty
      ? null
      : visits.map((v) => v.reduction).reduce((a, b) => a + b) / visits.length;
  final improved = visits.where((v) => v.reduction > 0).length;

  // The chart covers the chosen period; all time shows the last 6 months
  // (the stress checks kept on the phone and the server for the chart).
  final chartStart = from ?? generatedAt.subtract(const Duration(days: 180));
  final chartLabel = from == null ? 'Last 6 months' : rangeLabel;

  String avgText() {
    if (avg == null) return '-';
    final s = avg.toStringAsFixed(1);
    return avg > 0 ? '+$s' : s;
  }

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 34, 36, 40),
        buildBackground: (context) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Container(color: _C.page),
        ),
      ),
      footer: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _text(
              'EcoWell is a wellness tool, not a medical or diagnostic '
              'product.',
              size: 7.5,
              color: _C.muted,
            ),
            _text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              size: 7.5,
              color: _C.muted,
            ),
          ],
        ),
      ),
      build: (context) => [
        // ── Title and who it is for ──
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text(
                  'ECOWELL',
                  size: 9,
                  bold: true,
                  color: _C.teal,
                  letterSpacing: 1.8,
                ),
                pw.SizedBox(height: 6),
                _text('Wellness', size: 30, bold: true),
                _text('Summary', size: 30, bold: true),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                _text(userName, size: 10.5, bold: true),
                pw.SizedBox(height: 2),
                _text(rangeLabel, size: 9.5, color: _C.muted),
                _text(
                  'Created ${_date(generatedAt)}, ${_time(generatedAt)}',
                  size: 9.5,
                  color: _C.muted,
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 20),

        // ── Average, visits, streak ──
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 3,
              child: pw.SizedBox(
                height: 118,
                child: _card(
                  radius: 18,
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: pw.Row(
                    children: [
                      if (visits.isNotEmpty) ...[
                        _ring(
                          improved / visits.length,
                          '$improved/${visits.length}',
                          'improved',
                        ),
                        pw.SizedBox(width: 16),
                      ],
                      pw.Expanded(
                        child: pw.Column(
                          mainAxisAlignment: pw.MainAxisAlignment.center,
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            _text(
                              'Average Stress Reduction',
                              size: 9,
                              color: _C.muted,
                            ),
                            pw.SizedBox(height: 2),
                            _text(
                              avgText(),
                              size: 36,
                              bold: true,
                              color: _C.indigoDark,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              flex: 2,
              child: pw.Column(
                children: [
                  _statCard('Visits', '${visits.length}'),
                  pw.SizedBox(height: 10),
                  _statCard(
                    'Current streak',
                    '$streakCount ${streakCount == 1 ? 'day' : 'days'}',
                  ),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 16),

        // ── Your stress over time ──
        _stressSection(
          checks: checks,
          visits: visits,
          start: chartStart,
          end: generatedAt,
          rangeLabel: chartLabel,
        ),

        // ── Visit history (page 2 on) ──
        pw.NewPage(),
        _text('Visit history', size: 20, bold: true),
        pw.SizedBox(height: 3),
        _text(
          'Oldest to newest. The bar shows how far your stress score moved '
          '(PSS-4, 0 is low and 16 is high).',
          size: 9,
          color: _C.muted,
        ),
        pw.SizedBox(height: 14),
        if (visits.isEmpty)
          _text('No finished visits in this period.', size: 10)
        else
          for (final v in visits) _visitCard(v),
        pw.SizedBox(height: 6),
        pw.Container(
          padding: const pw.EdgeInsets.only(top: 12),
          decoration: pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _C.border, width: 0.8)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.RichText(
                text: pw.TextSpan(
                  style: pw.TextStyle(fontSize: 8.5, color: _C.muted),
                  children: [
                    pw.TextSpan(
                      text: 'How to read this. ',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        color: _C.ink,
                      ),
                    ),
                    const pw.TextSpan(
                      text:
                          'PSS-4 stress scores run from 0 (low) to 16 (high). '
                          'The Stress Reduction Score is the score before the '
                          'visit minus the score after it, so a positive '
                          'number means stress went down. Quiet is the '
                          "user's rating of how calm the place felt (1 to 5).",
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                'EcoWell is a wellness tool, not a medical or diagnostic '
                'product. This summary is self-reported and is not a '
                'clinical assessment.',
                style: pw.TextStyle(
                  fontSize: 8.5,
                  color: _C.muted,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return doc.save();
}
