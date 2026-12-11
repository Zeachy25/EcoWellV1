/// One finished visit, as far as the "best time outside" line needs it.
class VisitSample {
  const VisitSample({required this.start, this.reduction});

  /// When the visit started (local time).
  final DateTime start;

  /// Stress Reduction Score (pre score minus post score, -16 to 16; higher
  /// means calmer after the visit). Null when the visit has no scores.
  final int? reduction;

  Map<String, dynamic> toJson() => {
    'start': start.toIso8601String(),
    'reduction': reduction,
  };

  static VisitSample? fromJson(Object? j) {
    if (j is! Map) return null;
    final start = DateTime.tryParse('${j['start']}');
    if (start == null) return null;
    return VisitSample(
      start: start.toLocal(),
      reduction: (j['reduction'] as num?)?.toInt(),
    );
  }
}

/// What the user's own visits say about good times to go outside:
/// the hour they usually start a visit, the hour their visits calm them
/// most, and a 0-1 score for every hour of the day.
///
/// Each hour's score mixes how often the user visits then (60%) with how
/// much those visits lowered their stress (40%). Neighbouring hours count
/// half, so 4:50 PM and 5:10 PM visits both support "around 5 PM".
class VisitHabits {
  VisitHabits._(this.visitCount, this._score, this.usualHour, this.calmestHour);

  /// Fewer finished visits than this: not enough to call it a habit, so
  /// Home keeps the weather-only line.
  static const minVisits = 5;

  factory VisitHabits.from(List<VisitSample> visits) {
    final count = List<double>.filled(24, 0);
    final reductionSum = List<double>.filled(24, 0);
    final reductionCount = List<double>.filled(24, 0);

    for (final v in visits) {
      final h = v.start.hour;
      for (final (hour, weight) in [(h - 1, 0.5), (h, 1.0), (h + 1, 0.5)]) {
        if (hour < 0 || hour > 23) continue;
        count[hour] += weight;
        if (v.reduction case final r?) {
          reductionSum[hour] += r * weight;
          reductionCount[hour] += weight;
        }
      }
    }

    final maxCount = count.reduce((a, b) => a > b ? a : b);
    final avg = [
      for (var h = 0; h < 24; h++)
        reductionCount[h] == 0 ? null : reductionSum[h] / reductionCount[h],
    ];
    final known = [
      for (final a in avg)
        if (a != null) a,
    ];
    final lowest = known.isEmpty ? 0.0 : known.reduce((a, b) => a < b ? a : b);
    final highest = known.isEmpty
        ? 0.0
        : known.reduce((a, b) => a > b ? a : b);

    final score = [
      for (var h = 0; h < 24; h++)
        maxCount == 0
            ? 0.0
            : 0.6 * (count[h] / maxCount) +
                  0.4 *
                      (avg[h] == null || highest == lowest
                          ? 0
                          : (avg[h]! - lowest) / (highest - lowest)),
    ];

    // Usual hour: the most visited hour, counting only visits that started
    // in it (at least 2), not the half weights of the neighbours.
    final exact = List<int>.filled(24, 0);
    for (final v in visits) {
      exact[v.start.hour]++;
    }
    int? usual;
    for (var h = 0; h < 24; h++) {
      if (exact[h] >= 2 && (usual == null || exact[h] > exact[usual])) {
        usual = h;
      }
    }

    // Calmest hour: the best average Stress Reduction Score, from at least
    // 2 scored visits, and only when those visits really helped (> 0).
    int? calmest;
    for (var h = 0; h < 24; h++) {
      final a = avg[h];
      if (a == null || a <= 0 || reductionCount[h] < 2) continue;
      if (calmest == null || a > avg[calmest]!) calmest = h;
    }

    return VisitHabits._(visits.length, score, usual, calmest);
  }

  final int visitCount;
  final List<double> _score;

  /// Hour (0-23) the user most often starts a visit, or null.
  final int? usualHour;

  /// Hour (0-23) around which visits lowered stress the most, or null.
  final int? calmestHour;

  bool get hasEnough => visitCount >= minVisits;

  /// 0 (no visits around this hour) to 1 (the user's strongest hour).
  double scoreFor(int hour) => hour < 0 || hour > 23 ? 0 : _score[hour];
}
