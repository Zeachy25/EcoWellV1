/// The rating of a place that is NOT a registered green space: ready-made
/// answers the user taps in the post (supabase/community_places.sql).
/// Registered green spaces are reviewed after a visit instead.
library;

import '../../reviews/domain/place_review.dart' show quietLevelLabels;

/// "How calming is this place?" The keys are what the database stores.
enum CalmAnswer {
  veryCalming('very_calming', 'Very calming'),
  calming('calming', 'Calming'),
  okay('okay', 'Just okay'),
  notCalming('not_calming', 'Not calming');

  const CalmAnswer(this.key, this.label);

  final String key;
  final String label;
}

/// "How quiet was it?", quietest first. The levels are the same 1 to 5 as
/// the Quiet Score of green spaces.
const quietAnswerLevels = [5, 4, 3, 2, 1];

String quietAnswerLabel(int level) => quietLevelLabels[level - 1];

/// Where the post's location came from. All of them count for a
/// recommendation; it is saved so they can be compared later.
enum LocationSource {
  photo, // read from the photo file
  camera, // the phone's GPS when the photo was taken in EcoWell
  manual, // chosen by the user
}

/// The answers so far. [quiet] is optional.
class PlaceRating {
  const PlaceRating({required this.calm, this.quiet});

  final CalmAnswer calm;
  final int? quiet;

  /// Both questions answered.
  bool get isComplete => quiet != null;

  /// "Very calming · Quiet"
  String get summary => [
    calm.label,
    if (quiet case final level?) quietAnswerLabel(level),
  ].join(' · ');
}

/// A [PlaceRating] with where it was given, ready to send with the post.
class PlaceRatingDraft {
  const PlaceRatingDraft({
    required this.rating,
    required this.source,
    this.lat,
    this.lng,
  });

  final PlaceRating rating;
  final LocationSource source;

  /// Where the photo was taken; null when the location was added by hand
  /// (the server then uses the place's pin).
  final double? lat;
  final double? lng;

  Map<String, dynamic> toParams() => {
    'p_calm': rating.calm.key,
    'p_quiet_level': rating.quiet,
    'p_location_source': source.name,
    'p_lat': lat,
    'p_lng': lng,
  };
}
