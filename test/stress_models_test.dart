import 'package:ecowell/features/stress/domain/stress_models.dart';
import 'package:flutter_test/flutter_test.dart';

StressCheck _c(int total, DateTime at) =>
    StressCheck(id: '$total-${at.millisecondsSinceEpoch}', total: total, at: at);

void main() {
  final day = DateTime(2026, 12, 1, 9);

  test('usual score needs 2 earlier checks and uses the middle value', () {
    expect(usualScore([_c(8, day)]), isNull);
    expect(
      usualScore([_c(4, day), _c(10, day), _c(6, day)]),
      6,
    );
  });

  test('compares a score with the usual level', () {
    expect(compareToUsual(7, null), 'Your first checks');
    expect(compareToUsual(7, 7), contains('About'));
    expect(compareToUsual(3, 9), contains('lower'));
    expect(compareToUsual(13, 7), 'Higher than your usual');
    expect(compareToUsual(8, 7), 'A bit higher than your usual');
  });

  test('heavy stretch is the last 3 checks at 12 or more', () {
    expect(heavyStretch([_c(12, day), _c(14, day), _c(13, day)]), isTrue);
    expect(heavyStretch([_c(12, day), _c(9, day), _c(13, day)]), isFalse);
    expect(heavyStretch([_c(15, day), _c(15, day)]), isFalse);
  });

  test('visit-day gap compares visit days with other days', () {
    final visit = DateTime(2026, 12, 1);
    final checks = [
      _c(4, DateTime(2026, 12, 1, 8)),
      _c(6, DateTime(2026, 12, 1, 18)),
      _c(10, DateTime(2026, 12, 2, 8)),
      _c(12, DateTime(2026, 12, 3, 8)),
    ];
    expect(visitDayGap(checks, {visit}), 6);
    expect(visitDayGap(checks.sublist(0, 3), {visit}), isNull);
  });
}
