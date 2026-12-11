import 'package:ecowell/features/explore/domain/recommended_place.dart';
import 'package:flutter_test/flutter_test.dart';

RecommendedPlace place(
  String name, {
  int visits = 0,
  int scored = 0,
  double? reduction,
  double? rating,
  int ratings = 0,
  double? quiet,
  int quietRatings = 0,
}) => RecommendedPlace.fromJson({
  'visit_count': visits,
  'scored_visits': scored,
  'avg_reduction': reduction,
  'rating_avg': rating,
  'rating_count': ratings,
  'place': {
    'id': name,
    'name': name,
    'lat': 6.95,
    'lng': 126.2,
    'quiet_score_avg': quiet,
    'quiet_rating_count': quietRatings,
  },
})!;

void main() {
  final park = place('Park', visits: 40, scored: 38, reduction: 2.1,
      rating: 4.6, ratings: 20, quiet: 3.6, quietRatings: 18);
  final trail = place('Trail', visits: 12, scored: 12, reduction: 3.0,
      rating: 4.5, ratings: 6, quiet: 4.4, quietRatings: 7);
  final beach = place('Beach', visits: 65, scored: 60, reduction: 2.6,
      rating: 4.8, ratings: 30, quiet: 3.4, quietRatings: 25);
  // One great visit and one 5-star rating: not enough data to be ranked.
  final newcomer = place('New', visits: 1, scored: 1, reduction: 6,
      rating: 5, ratings: 1, quiet: 5, quietRatings: 1);
  // Stress went up on average: never "Most calming".
  final noisy = place('Noisy', visits: 10, scored: 10, reduction: -0.5);
  final all = [park, trail, beach, newcomer, noisy];

  List<String> names(PlaceRanking r) =>
      [for (final p in rankPlaces(all, r)) p.space.name];

  test('each ranking sorts by its own value only', () {
    expect(names(PlaceRanking.calming), ['Trail', 'Beach', 'Park']);
    expect(names(PlaceRanking.quiet), ['Trail', 'Park', 'Beach']);
    expect(names(PlaceRanking.rated), ['Beach', 'Park', 'Trail']);
    expect(names(PlaceRanking.visited), ['Beach', 'Park', 'Trail', 'Noisy']);
  });

  test('fewer than 3 visits or ratings: not ranked', () {
    for (final r in PlaceRanking.values) {
      expect(names(r), isNot(contains('New')));
    }
  });

  test('a place where stress went up is not calming', () {
    expect(names(PlaceRanking.calming), isNot(contains('Noisy')));
  });

  test('ties: more visits or ratings first', () {
    final a = place('A', rating: 4.5, ratings: 4);
    final b = place('B', rating: 4.5, ratings: 9);
    expect(
      [for (final p in rankPlaces([a, b], PlaceRanking.rated)) p.space.name],
      ['B', 'A'],
    );
  });

  test('older server answer without scored_visits still works', () {
    final p = RecommendedPlace.fromJson({
      'visit_count': 5,
      'avg_reduction': 1.5,
      'place': {'id': 'x', 'name': 'X', 'lat': 0, 'lng': 0},
    })!;
    expect(p.countFor(PlaceRanking.calming), 5);
    expect(p.rankable(PlaceRanking.calming), isTrue);
  });
}
