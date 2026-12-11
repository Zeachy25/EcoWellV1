import '../../dashboard/domain/dashboard_models.dart';
import 'stress_models.dart';

/// Every score for the chart and the history list: anytime checks plus the
/// before and after scores of visits. Newest first.
List<StressPoint> stressPoints(
  List<StressCheck> checks,
  List<VisitRecord> visits,
) {
  final points = <StressPoint>[
    for (final c in checks)
      StressPoint(at: c.at, score: c.total, kind: StressPointKind.check),
    for (final v in visits) ...[
      StressPoint(
        at: v.entryTime,
        score: v.preScore,
        kind: StressPointKind.beforeVisit,
        placeName: v.placeName,
      ),
      if (v.exitTime != null)
        StressPoint(
          at: v.exitTime!,
          score: v.postScore,
          kind: StressPointKind.afterVisit,
          placeName: v.placeName,
        ),
    ],
  ]..sort((a, b) => b.at.compareTo(a.at));
  return points;
}

/// The days (local midnight) with a visit.
Set<DateTime> visitDaysOf(List<VisitRecord> visits) => {
  for (final v in visits)
    DateTime(v.entryTime.year, v.entryTime.month, v.entryTime.day),
};
