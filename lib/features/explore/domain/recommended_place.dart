import '../../map/domain/green_space.dart';

/// A green space with its Good place score (supabase/recommended_places.sql).
///
/// The score (0-100) says how good the place is for de-stressing: how much
/// visitors' stress went down, star rating, quiet and good review tags. The
/// number of visits never raises it; it only decides whether there is
/// [enough] data to recommend the place.
class RecommendedPlace {
  const RecommendedPlace({
    required this.space,
    required this.score,
    required this.enough,
    this.visitCount = 0,
    this.recentVisits = 0,
    this.avgReduction,
    this.ratingAvg,
    this.ratingCount = 0,
    this.quietAvg,
    this.reviewCount = 0,
    this.topTags = const [],
  });

  final GreenSpace space;
  final int score;

  /// Enough visits and reviews to trust the score.
  final bool enough;

  /// Completed visits in the last 180 days / in the last 30 days.
  final int visitCount;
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
        score: (j['score'] as num?)?.round() ?? 0,
        enough: j['enough'] == true,
        visitCount: (j['visit_count'] as num?)?.toInt() ?? 0,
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

  /// "Great" / "Very good" / "Good" / "Okay", shown next to the score.
  String get scoreLabel => switch (score) {
    >= 85 => 'Great',
    >= 70 => 'Very good',
    >= 55 => 'Good',
    _ => 'Okay',
  };

  /// "↓3.4" (calmer), "↑0.4" (less calm), "±0" or null without visits.
  String? get stressText {
    final r = avgReduction;
    if (r == null) return null;
    if (r > 0) return '↓${r.toStringAsFixed(1)}';
    if (r < 0) return '↑${r.abs().toStringAsFixed(1)}';
    return '±0';
  }

  bool get calm => (quietAvg ?? space.quietScoreAvg ?? 0) >= 4;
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

/// "Top rated": places with enough data, best score first.
List<RecommendedPlace> topRated(List<RecommendedPlace> all) =>
    [for (final p in all) if (p.enough) p]
      ..sort((a, b) => b.score.compareTo(a.score));

/// "Hidden gems": very good places few people visited lately (at most
/// [maxRecentVisits] in 30 days), not already in the top 3.
List<RecommendedPlace> hiddenGems(
  List<RecommendedPlace> all, {
  int minScore = 70,
  int maxRecentVisits = 3,
}) {
  final top = topRated(all);
  final topIds = {for (final p in top.take(3)) p.space.id};
  return [
    for (final p in top)
      if (p.score >= minScore &&
          p.recentVisits <= maxRecentVisits &&
          !topIds.contains(p.space.id))
        p,
  ];
}

/// Filters on "See all".
enum RecommendedFilter {
  all('All'),
  calm('Calm'),
  shaded('Shaded'),
  clean('Clean'),
  nearMe('Near me');

  const RecommendedFilter(this.label);
  final String label;
}

/// Applies [filter]; "Near me" keeps the good places within [nearKm] and
/// sorts them by distance ([distanceKm] returns null when unknown).
List<RecommendedPlace> filterRecommended(
  List<RecommendedPlace> ranked,
  RecommendedFilter filter, {
  double? Function(RecommendedPlace)? distanceKm,
  double nearKm = 5,
}) {
  switch (filter) {
    case RecommendedFilter.all:
      return ranked;
    case RecommendedFilter.calm:
      return [for (final p in ranked) if (p.calm) p];
    case RecommendedFilter.shaded:
      return [for (final p in ranked) if (p.hasTag('shade')) p];
    case RecommendedFilter.clean:
      return [for (final p in ranked) if (p.hasTag('clean')) p];
    case RecommendedFilter.nearMe:
      if (distanceKm == null) return ranked;
      final near = [
        for (final p in ranked)
          if ((distanceKm(p) ?? double.infinity) <= nearKm) p,
      ];
      near.sort(
        (a, b) => (distanceKm(a) ?? 0).compareTo(distanceKm(b) ?? 0),
      );
      return near;
  }
}
