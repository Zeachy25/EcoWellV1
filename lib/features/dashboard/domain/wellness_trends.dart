import 'dashboard_models.dart';

/// Average Stress Reduction Score for one period, and how many visits it
/// is based on (FR-05 wellness trends).
class PeriodAverage {
  const PeriodAverage(this.average, this.visits);

  /// Null when there were no visits in the period.
  final double? average;
  final int visits;
}

class WellnessTrends {
  const WellnessTrends({
    required this.thisWeek,
    required this.lastWeek,
    required this.thisMonth,
    required this.lastMonth,
  });

  final PeriodAverage thisWeek;
  final PeriodAverage lastWeek;
  final PeriodAverage thisMonth;
  final PeriodAverage lastMonth;
}

PeriodAverage _average(Iterable<VisitRecord> visits) {
  final list = visits.toList();
  if (list.isEmpty) return const PeriodAverage(null, 0);
  final sum = list.fold<int>(0, (s, v) => s + v.reduction);
  return PeriodAverage(sum / list.length, list.length);
}

/// Weekly (Monday start) and monthly averages from [visits], as of [now].
WellnessTrends wellnessTrends(List<VisitRecord> visits, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final weekStart = today.subtract(Duration(days: today.weekday - 1));
  final lastWeekStart = weekStart.subtract(const Duration(days: 7));
  final monthStart = DateTime(now.year, now.month);
  final lastMonthStart = DateTime(now.year, now.month - 1);

  bool inRange(VisitRecord v, DateTime from, DateTime to) {
    final t = v.entryTime;
    return !t.isBefore(from) && t.isBefore(to);
  }

  final farFuture = today.add(const Duration(days: 1));
  return WellnessTrends(
    thisWeek: _average(visits.where((v) => inRange(v, weekStart, farFuture))),
    lastWeek: _average(
      visits.where((v) => inRange(v, lastWeekStart, weekStart)),
    ),
    thisMonth: _average(visits.where((v) => inRange(v, monthStart, farFuture))),
    lastMonth: _average(
      visits.where((v) => inRange(v, lastMonthStart, monthStart)),
    ),
  );
}
