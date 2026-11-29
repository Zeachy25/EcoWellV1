import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/dashboard/domain/wellness_trends.dart';
import 'package:flutter_test/flutter_test.dart';

VisitRecord _visit(DateTime at, int reduction) => VisitRecord(
  placeName: 'Park',
  entryTime: at,
  exitTime: null,
  preScore: 10,
  postScore: 10 - reduction,
  reduction: reduction,
);

void main() {
  // Saturday, Nov 28 2026; the week started Monday, Nov 23.
  final now = DateTime(2026, 11, 28, 9);

  test('splits visits into this and last week, this and last month', () {
    final t = wellnessTrends([
      _visit(DateTime(2026, 11, 27, 8), 4), // this week
      _visit(DateTime(2026, 11, 23, 8), 2), // this week (Monday)
      _visit(DateTime(2026, 11, 20, 8), 1), // last week
      _visit(DateTime(2026, 10, 30, 8), -2), // last month
    ], now);

    expect(t.thisWeek.average, 3);
    expect(t.thisWeek.visits, 2);
    expect(t.lastWeek.average, 1);
    expect(t.thisMonth.average, closeTo(7 / 3, 1e-9));
    expect(t.lastMonth.average, -2);
  });

  test('periods without visits have no average', () {
    final t = wellnessTrends(const [], now);
    expect(t.thisWeek.average, isNull);
    expect(t.lastMonth.visits, 0);
  });

  test('January compares with December of the year before', () {
    final t = wellnessTrends([
      _visit(DateTime(2026, 12, 15), 3),
    ], DateTime(2027, 1, 5));
    expect(t.lastMonth.average, 3);
    expect(t.thisMonth.average, isNull);
  });
}
