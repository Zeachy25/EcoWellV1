import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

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

String _time(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String _signed(int n) => n > 0 ? '+$n' : '$n';

/// Builds the "EcoWell wellness summary" PDF on the phone (nothing is
/// uploaded): the date range, each visit with its before and after PSS-4
/// scores, Stress Reduction Score and Table 2 label, quiet rating, and the
/// current streak.
Future<Uint8List> buildVisitSummaryPdf({
  required String userName,
  required String rangeLabel,
  required List<VisitExportRow> visits,
  required int streakCount,
  required DateTime generatedAt,
}) {
  final doc = pw.Document(title: 'EcoWell wellness summary', author: 'EcoWell');
  final green = PdfColor.fromHex('#2E8B57');
  final avg = visits.isEmpty
      ? null
      : visits.map((v) => v.reduction).reduce((a, b) => a + b) / visits.length;

  pw.Widget stat(String label, String value) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(8),
      margin: const pw.EdgeInsets.only(right: 8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 2),
          pw.Text(
            value,
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    ),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'EcoWell wellness summary',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: green,
            ),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
      build: (context) => [
        pw.SizedBox(height: 8),
        pw.Text('Name: $userName'),
        pw.Text('Period: $rangeLabel'),
        pw.Text(
          'Created: ${_date(generatedAt)}, ${_time(generatedAt)}',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          children: [
            stat('Visits', '${visits.length}'),
            stat(
              'Average Stress Reduction',
              avg == null ? '-' : avg.toStringAsFixed(1),
            ),
            stat('Current streak', '$streakCount day(s)'),
          ],
        ),
        pw.SizedBox(height: 16),
        if (visits.isEmpty)
          pw.Text('No finished visits in this period.')
        else
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: pw.BoxDecoration(color: green),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignments: {
              3: pw.Alignment.center,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
              7: pw.Alignment.center,
            },
            headers: [
              'Date',
              'Place',
              'Minutes',
              'Before',
              'After',
              'Reduction',
              'Meaning',
              'Quiet',
            ],
            data: [
              for (final v in visits)
                [
                  '${_date(v.start)}\n${_time(v.start)}',
                  v.placeName,
                  v.minutes?.toString() ?? '-',
                  '${v.preScore}',
                  '${v.postScore}',
                  _signed(v.reduction),
                  StressBand.of(v.reduction).label,
                  v.quietRating == null ? '-' : '${v.quietRating}/5',
                ],
            ],
          ),
        pw.SizedBox(height: 16),
        pw.Text(
          'How to read this: PSS-4 stress scores run from 0 (low) to 16 '
          '(high). The Stress Reduction Score is the score before the visit '
          'minus the score after it, so a positive number means stress went '
          'down. Quiet is the user\'s rating of how calm the place felt '
          '(1 to 5).',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          'EcoWell is a wellness tool, not a medical or diagnostic product. '
          'This summary is self-reported and is not a clinical assessment.',
          style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic),
        ),
      ],
    ),
  );
  return doc.save();
}
