import '../../map/domain/green_space.dart';

/// A green space with the plain totals it is ranked by
/// (supabase/recommended_rankings.sql). There is no combined score: places
/// are ranked by one [PlaceRanking] at a time.
class RecommendedPlace {
  const RecommendedPlace({
    required this.space,
    this.visitCount = 0,
    this.scoredVisits = 0,
    this.recentVisits = 0,
    this.avgReduction,
    this.ratingAvg,
    this.ratingCount = 0,
    this.quietAvg,
    this.reviewCount = 0,
    this.topTags = const [],
  });

  final GreenSpace space;

  /// All completed visits / those in the last 30 days.
  final int visitCount;

  /// Of [visitCount], the visits with both stress checks (behind
  /// [avgReduction]).
  final int scoredVisits;
  final int recentVisits;

  /// Average Stress Reduction Score (before minus after; > 0 = calmer).
  final double? avgReduction;
  final double? ratingAvg;
  final int ratingCount;
  final double? quietAvg;
  final int reviewCount;

  /// The review tags given most (up to 2), e.g. ['shade', 'birdsong'].
  final List<String> topTags;

  static RecommendedPlace? fromJson(Map<String, dynamic> j) {
    final place = j['place'];
    if (place is! Map) return null;
    try {
      return RecommendedPlace(
        space: GreenSpace.fromJson(Map<String, dynamic>.from(place)),
        visitCount: (j['visit_count'] as num?)?.toInt() ?? 0,
        // Older server function: no count of scored visits, use all visits.
        scoredVisits:
            (j['scored_visits'] as num?)?.toInt() ??
            (j['visit_count'] as num?)?.toInt() ??
            0,
        recentVisits: (j['recent_visits'] as num?)?.toInt() ?? 0,
        avgReduction: (j['avg_reduction'] as num?)?.toDouble(),
        ratingAvg: (j['rating_avg'] as num?)?.toDouble(),
        ratingCount: (j['rating_count'] as num?)?.toInt() ?? 0,
        quietAvg: (j['quiet_avg'] as num?)?.toDouble(),
        reviewCount: (j['review_count'] as num?)?.toInt() ?? 0,
        topTags: [
          for (final t in (j['top_tags'] as List?) ?? const []) '$t',
        ],
      );
    } catch (_) {
      return null; // a broken row is left out, not the whole list
    }
  }

  /// "↓3.4" (calmer), "↑0.4" (less calm), "±0" or null without visits.
  String? get stressText {
    final r = avgReduction;
    if (r == null) return null;
    if (r > 0) return '↓${r.toStringAsFixed(1)}';
    if (r < 0) return '↑${r.abs().toStringAsFixed(1)}';
    return '±0';
  }

  bool hasTag(String tag) => topTags.contains(tag);
}

/// Review tag ids to the words shown on a place.
const reviewTagLabels = {
  'birdsong': 'Birdsong',
  'shade': 'Shade',
  'not_crowded': 'Not crowded',
  'clean': 'Clean',
  'fresh_air': 'Fresh air',
  'benches': 'Benches',
};

/// The ways places can be ranked. Each uses ONE thing visitors give after
/// a visit; there are no weights and no combined score.
enum PlaceRanking {
  calming(
    'Most calming',
    'Places where visitors\u2019 stress dropped the most',
    'Average drop in stress (stress check before minus after) over all '
        'completed visits.',
  ),
  quiet(
    'Quietest',
    'Places with the best Quiet Score from visitors',
    'The Quiet Score visitors gave the place (average, 1 to 5).',
  ),
  rated(
    'Top rated',
    'Places with the highest star ratings',
    'Average star rating in visitors\u2019 reviews (1 to 5).',
  ),
  visited(
    'Most visited',
    'Places people visit the most',
    'All completed visits. Shows what is popular, '
        'not what is best.',
  );

  const PlaceRanking(this.label, this.subtitle, this.explanation);

  final String label;

  /// One line under "Recommended for you".
  final String subtitle;

  /// What the number is, for "How places are ranked".
  final String explanation;
}

/// A place is only ranked by a value with at least this many visits or
/// ratings behind it, so one visitor cannot put a place on top.
const kMinRankingCount = 3;

extension PlaceRankingValues on RecommendedPlace {
  /// The number [ranking] sorts by, or null when the place has none.
  double? valueFor(PlaceRanking ranking) => switch (ranking) {
    PlaceRanking.calming => avgReduction,
    PlaceRanking.quiet => space.quietScoreAvg,
    PlaceRanking.rated => ratingAvg,
    PlaceRanking.visited => visitCount == 0 ? null : visitCount.toDouble(),
  };

  /// How many visits or ratings are behind [valueFor].
  int countFor(PlaceRanking ranking) => switch (ranking) {
    PlaceRanking.calming => scoredVisits,
    PlaceRanking.quiet => space.quietRatingCount,
    PlaceRanking.rated => ratingCount,
    PlaceRanking.visited => visitCount,
  };

  /// Enough data to be ranked by [ranking].
  bool rankable(PlaceRanking ranking) {
    final value = valueFor(ranking);
    if (value == null || countFor(ranking) < kMinRankingCount) return false;
    // A place where stress went up on average is not "calming".
    if (ranking == PlaceRanking.calming && value <= 0) return false;
    return true;
  }

  /// The value as shown: "↓2.8", "4.4", "★ 4.6", "42".
  String valueText(PlaceRanking ranking) => switch (ranking) {
    PlaceRanking.calming => stressText ?? '–',
    PlaceRanking.quiet => space.quietScoreAvg?.toStringAsFixed(1) ?? '–',
    PlaceRanking.rated => '★ ${ratingAvg?.toStringAsFixed(1) ?? '–'}',
    PlaceRanking.visited => '$visitCount',
  };

  /// What the value is: "avg stress drop", "Quiet Score", ...
  String unitText(PlaceRanking ranking) => switch (ranking) {
    PlaceRanking.calming => 'avg stress drop',
    PlaceRanking.quiet => 'Quiet Score',
    PlaceRanking.rated => 'stars',
    PlaceRanking.visited => visitCount == 1 ? 'visit' : 'visits',
  };

  /// What the value is based on: "15 visits", "12 ratings", ...
  String basisText(PlaceRanking ranking) {
    final n = countFor(ranking);
    return switch (ranking) {
      PlaceRanking.calming => '$n ${n == 1 ? 'visit' : 'visits'}',
      PlaceRanking.quiet ||
      PlaceRanking.rated => '$n ${n == 1 ? 'rating' : 'ratings'}',
      PlaceRanking.visited => 'all time',
    };
  }
}

/// The places with enough data for [ranking], best first (ties: more
/// visits or ratings behind the value, then by name).
List<RecommendedPlace> rankPlaces(
  List<RecommendedPlace> all,
  PlaceRanking ranking,
) {
  final list = [
    for (final p in all)
      if (p.rankable(ranking)) p,
  ];
  list.sort((a, b) {
    final byValue = b.valueFor(ranking)!.compareTo(a.valueFor(ranking)!);
    if (byValue != 0) return byValue;
    final byCount = b.countFor(ranking).compareTo(a.countFor(ranking));
    if (byCount != 0) return byCount;
    return a.space.name.toLowerCase().compareTo(b.space.name.toLowerCase());
  });
  return list;
}