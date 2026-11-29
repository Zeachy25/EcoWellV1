import 'dart:convert';

import 'package:ecowell/features/dashboard/domain/visit_summary_pdf.dart';
import 'package:ecowell/features/visit/domain/stress_band.dart';
import 'package:flutter_test/flutter_test.dart';

VisitExportRow _visit(int i) => VisitExportRow(
  placeName: 'Green space ${i + 1}',
  start: DateTime(2026, 1, 1, 8).add(Duration(days: i)),
  end: DateTime(2026, 1, 1, 8, 40).add(Duration(days: i)),
  preScore: 12 - i % 6,
  postScore: 6 + i % 4,
  quietRating: i % 5 + 1,
);

Future<List<int>> _pdf(int visits) => buildVisitSummaryPdf(
  userName: 'Reyan',
  rangeLabel: 'All time',
  visits: [for (var i = 0; i < visits; i++) _visit(i)],
  streakCount: 3,
  generatedAt: DateTime(2026, 11, 28, 9),
);

bool _isPdf(List<int> bytes) =>
    bytes.length > 500 && ascii.decode(bytes.sublist(0, 5)) == '%PDF-';

void main() {
  test('builds a PDF with no visits', () async {
    expect(_isPdf(await _pdf(0)), isTrue);
  });

  test('builds a PDF with one visit', () async {
    expect(_isPdf(await _pdf(1)), isTrue);
  });

  test('200 visits flow over several pages', () async {
    final one = await _pdf(1);
    final many = await _pdf(200);
    expect(_isPdf(many), isTrue);
    expect(many.length, greaterThan(one.length * 3));
  });

  group('Table 2 bands (gaps at 8 and -4 closed)', () {
    test('each score has exactly one label', () {
      expect(StressBand.of(16), StressBand.substantialImprovement);
      expect(StressBand.of(8), StressBand.substantialImprovement);
      expect(StressBand.of(7), StressBand.moderateImprovement);
      expect(StressBand.of(4), StressBand.moderateImprovement);
      expect(StressBand.of(3), StressBand.slightImprovement);
      expect(StressBand.of(1), StressBand.slightImprovement);
      expect(StressBand.of(0), StressBand.noChange);
      expect(StressBand.of(-1), StressBand.slightDecline);
      expect(StressBand.of(-3), StressBand.slightDecline);
      expect(StressBand.of(-4), StressBand.notableDecline);
      expect(StressBand.of(-16), StressBand.notableDecline);
    });

    test('support contacts after high stress or a notable rise', () {
      expect(needsSupportContacts(postScore: 13, reduction: 1), isTrue);
      expect(needsSupportContacts(postScore: 6, reduction: -4), isTrue);
      expect(needsSupportContacts(postScore: 6, reduction: 2), isFalse);
      expect(needsSupportContacts(postScore: 11, reduction: -3), isFalse);
    });
  });
}
