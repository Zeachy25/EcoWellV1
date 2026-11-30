/// Place reviews: overall stars (how was the visit) and a separate quiet
/// level (how calm it sounded). One review per person per place, written
/// after a completed visit (`supabase/place_reviews.sql`).
library;

/// Quiet levels 1..5, as the review screen asks them.
const quietLevelLabels = [
  'Very noisy',
  'Noisy',
  'Okay',
  'Quiet',
  'Very quiet',
];

/// One line under each quiet level on the review screen.
const quietLevelHints = [
  'Traffic or loud music',
  'People talking nearby',
  'Some sounds, still fine',
  'Mostly nature sounds',
  'Only birds and wind',
];

/// Overall stars 1..5.
const overallLabels = ['Poor', 'Fair', 'Good', 'Great', 'Amazing'];

/// Tags people can pick. The keys are what the database stores.
const reviewTags = <String, String>{
  'birdsong': 'Birdsong',
  'shade': 'Shade',
  'not_crowded': 'Not crowded',
  'clean': 'Clean',
  'fresh_air': 'Fresh air',
  'benches': 'Benches',
};

/// Longest review text the database accepts.
const reviewMaxLength = 500;

/// "What people say" is only shown once this many people reviewed, so one
/// person's tags do not look like everyone's opinion.
const minReviewsForTags = 3;

String reviewTagLabel(String key) => reviewTags[key] ?? key;

/// The label for an average quiet level (1.0 – 5.0):
/// below 1.5 Very noisy, below 2.5 Noisy, below 3.5 Okay, below 4.5 Quiet,
/// otherwise Very quiet.
String quietLabelFor(double average) {
  if (average < 1.5) return quietLevelLabels[0];
  if (average < 2.5) return quietLevelLabels[1];
  if (average < 3.5) return quietLevelLabels[2];
  if (average < 4.5) return quietLevelLabels[3];
  return quietLevelLabels[4];
}

/// The label for one person's quiet level (1..5).
String quietLabelForLevel(int level) =>
    quietLevelLabels[level.clamp(1, 5) - 1];

String reviewCountLabel(int count) =>
    '$count ${count == 1 ? 'review' : 'reviews'}';

/// "4.5 · 12 reviews", "12 reviews" (no stars given yet) or "No reviews yet".
String reviewSummaryLabel(double? ratingAvg, int count) {
  if (count == 0) return 'No reviews yet';
  final reviews = reviewCountLabel(count);
  return ratingAvg == null
      ? reviews
      : '${ratingAvg.toStringAsFixed(1)} · $reviews';
}

class PlaceReview {
  const PlaceReview({
    required this.id,
    required this.placeId,
    required this.userId,
    required this.quietLevel,
    required this.createdAt,
    required this.updatedAt,
    this.rating,
    this.tags = const [],
    this.body,
    this.authorName = 'EcoWell user',
    this.authorAvatar,
  });

  final String id;
  final String placeId;
  final String userId;

  /// Overall stars. Null for reviews copied from the old quiet ratings.
  final int? rating;
  final int quietLevel;
  final List<String> tags;
  final String? body;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String authorName;
  final String? authorAvatar;

  /// Changed after it was first posted (a later visit or Edit).
  bool get edited => updatedAt.difference(createdAt).inMinutes >= 1;

  factory PlaceReview.fromJson(Map<String, dynamic> j) {
    final name = (j['author_name'] as String?)?.trim();
    final body = (j['body'] as String?)?.trim();
    final created = _time(j['created_at']);
    return PlaceReview(
      id: j['id'] as String,
      placeId: j['place_id'] as String,
      userId: j['user_id'] as String,
      rating: (j['rating'] as num?)?.toInt(),
      quietLevel: ((j['quiet_level'] as num?)?.toInt() ?? 3).clamp(1, 5),
      tags: [
        for (final t in (j['tags'] as List<dynamic>? ?? const []))
          if (t is String && reviewTags.containsKey(t)) t,
      ],
      body: body == null || body.isEmpty ? null : body,
      createdAt: created,
      updatedAt: j['updated_at'] == null ? created : _time(j['updated_at']),
      authorName: name == null || name.isEmpty ? 'EcoWell user' : name,
      authorAvatar: j['author_avatar'] as String?,
    );
  }

  static DateTime _time(Object? v) =>
      v is String ? DateTime.parse(v).toLocal() : DateTime.now();
}

/// What a person entered on the review screen.
class ReviewInput {
  const ReviewInput({
    required this.rating,
    required this.quietLevel,
    this.tags = const [],
    this.body,
  });

  final int rating;
  final int quietLevel;
  final List<String> tags;
  final String? body;

  Map<String, dynamic> toJson() => {
    'rating': rating,
    'quiet_level': quietLevel,
    'tags': tags,
    'body': body,
  };

  factory ReviewInput.fromJson(Map<String, dynamic> j) => ReviewInput(
    rating: (j['rating'] as num).toInt(),
    quietLevel: (j['quiet_level'] as num).toInt(),
    tags: [for (final t in (j['tags'] as List<dynamic>? ?? const [])) '$t'],
    body: j['body'] as String?,
  );
}

/// Averages and counts for the place page.
class ReviewSummary {
  const ReviewSummary({
    required this.reviewCount,
    required this.starCounts,
    required this.tagCounts,
    this.ratingAvg,
    this.quietAvg,
    this.mine,
  });

  final int reviewCount;
  final double? ratingAvg;
  final double? quietAvg;

  /// How many reviews gave 1, 2, 3, 4 and 5 stars (index 0 is 1 star).
  final List<int> starCounts;

  /// Tag key and how many reviews picked it, most picked first.
  final List<(String, int)> tagCounts;

  /// The signed-in user's own review of this place.
  final PlaceReview? mine;

  int get ratedCount => starCounts.fold(0, (a, b) => a + b);

  factory ReviewSummary.fromJson(Map<String, dynamic> j) {
    final stars = [
      for (final s in (j['stars'] as List<dynamic>? ?? const []))
        (s as num).toInt(),
    ];
    final mine = j['mine'];
    return ReviewSummary(
      reviewCount: (j['review_count'] as num?)?.toInt() ?? 0,
      ratingAvg: (j['rating_avg'] as num?)?.toDouble(),
      quietAvg: (j['quiet_avg'] as num?)?.toDouble(),
      starCounts: stars.length == 5 ? stars : const [0, 0, 0, 0, 0],
      tagCounts: [
        for (final t in (j['tags'] as List<dynamic>? ?? const []))
          if (t is Map && reviewTags.containsKey(t['tag']))
            (t['tag'] as String, (t['count'] as num).toInt()),
      ],
      mine: mine is Map
          ? PlaceReview.fromJson(Map<String, dynamic>.from(mine))
          : null,
    );
  }
}
