/// One "Check my stress" answer set (the 4 PSS-4 questions, anytime).
class StressCheck {
  const StressCheck({required this.id, required this.total, required this.at});

  final String id;

  /// 0-16, lower means less stress (same scoring as visits).
  final int total;
  final DateTime at;

  factory StressCheck.fromJson(Map<String, dynamic> json) => StressCheck(
    id: json['id'] as String? ?? '',
    total: (json['total'] as num?)?.toInt() ?? 0,
    at:
        DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'total': total,
    'created_at': at.toUtc().toIso8601String(),
  };
}

/// Where a point in "Your stress over time" comes from.
enum StressPointKind { check, beforeVisit, afterVisit }

/// One score on the stress chart or in the history list.
class StressPoint {
  const StressPoint({
    required this.at,
    required this.score,
    required this.kind,
    this.placeName,
  });

  final DateTime at;
  final int score;
  final StressPointKind kind;

  /// For visit points: where the visit was.
  final String? placeName;

  String get label => switch (kind) {
    StressPointKind.check => 'Stress check',
    StressPointKind.beforeVisit =>
      'Before visit${placeName == null ? '' : ' · $placeName'}',
    StressPointKind.afterVisit =>
      'After visit${placeName == null ? '' : ' · $placeName'}',
  };
}

/// Highest score (out of 16) of the "heavy days" support message.
const heavyScore = 12;

/// The user's usual level: the middle value of up to their last 10 checks
/// before this one. Null until there are at least 2 to compare with.
int? usualScore(List<StressCheck> previousNewestFirst) {
  final recent = previousNewestFirst.take(10).map((c) => c.total).toList()
    ..sort();
  if (recent.length < 2) return null;
  final mid = recent.length ~/ 2;
  return recent.length.isOdd
      ? recent[mid]
      : ((recent[mid - 1] + recent[mid]) / 2).round();
}

/// "A bit higher than your usual" and friends. Compares with the user's
/// own past checks; PSS-4 has no official cut-off, so no labels like "high
/// stress".
String compareToUsual(int score, int? usual) {
  if (usual == null) return 'Your first checks';
  final diff = score - usual;
  if (diff <= -3) return 'Much lower than your usual';
  if (diff <= -1) return 'A bit lower than your usual';
  if (diff == 0) return 'About your usual';
  if (diff <= 2) return 'A bit higher than your usual';
  return 'Higher than your usual';
}

/// The last 3 checks were all heavy: the result screen shows support lines.
bool heavyStretch(List<StressCheck> newestFirst) =>
    newestFirst.length >= 3 &&
    newestFirst.take(3).every((c) => c.total >= heavyScore);

/// How many points lower stress was on visit days than on other days, from
/// the anytime checks. Null without at least 2 checks on each kind of day.
double? visitDayGap(List<StressCheck> checks, Set<DateTime> visitDays) {
  final onVisit = <int>[];
  final other = <int>[];
  for (final c in checks) {
    final day = DateTime(c.at.year, c.at.month, c.at.day);
    (visitDays.contains(day) ? onVisit : other).add(c.total);
  }
  if (onVisit.length < 2 || other.length < 2) return null;
  double avg(List<int> v) => v.reduce((a, b) => a + b) / v.length;
  return avg(other) - avg(onVisit);
}
