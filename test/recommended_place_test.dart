import 'package:ecowell/features/explore/domain/recommended_place.dart';
import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:flutter_test/flutter_test.dart';

RecommendedPlace _p(
  String id, {
  int score = 80,
  bool enough = true,
  int recent = 0,
  double? quiet,
  List<String> tags = const [],
}) => RecommendedPlace(
  space: GreenSpace(id: id, name: id, lat: 0, lng: 0, boundary: const []),
  score: score,
  enough: enough,
  recentVisits: recent,
  quietAvg: quiet,
  topTags: tags,
);

void main() {
  test('reads the server row', () {
    final p = RecommendedPlace.fromJson({
      'score': 92,
      'enough': true,
      'visit_count': 12,
      'recent_visits': 4,
      'avg_reduction': 3.4,
      'rating_avg': 4.7,
      'rating_count': 9,
      'quiet_avg': 4.8,
      'review_count': 10,
      'top_tags': ['shade', 'birdsong'],
      'place': {'id': 'p1', 'name': 'Mati Forest Park', 'lat': 6.9, 'lng': 126.2},
    })!;
    expect(p.score, 92);
    expect(p.scoreLabel, 'Great');
    expect(p.stressText, '↓3.4');
    expect(p.topTags, ['shade', 'birdsong']);
    expect(p.calm, isTrue);
  });

  test('a place where stress went up says so', () {
    final p = RecommendedPlace(
      space: const GreenSpace(id: 'b', name: 'Baywalk', lat: 0, lng: 0, boundary: []),
      score: 40,
      enough: true,
      avgReduction: -0.4,
    );
    expect(p.stressText, '↑0.4');
    expect(p.scoreLabel, 'Okay');
  });

  test('top rated: only places with enough data, best first', () {
    final list = topRated([
      _p('a', score: 70),
      _p('b', score: 95),
      _p('new', score: 99, enough: false),
    ]);
    expect(list.map((p) => p.space.id), ['b', 'a']);
  });

  test('hidden gems: very good, few recent visits, not in the top 3', () {
    final all = [
      _p('t1', score: 95, recent: 1),
      _p('t2', score: 93, recent: 1),
      _p('t3', score: 91, recent: 1),
      _p('gem', score: 88, recent: 2),
      _p('busy', score: 86, recent: 20),
      _p('meh', score: 60, recent: 0),
    ];
    expect(hiddenGems(all).map((p) => p.space.id), ['gem']);
  });

  test('filters', () {
    final ranked = [
      _p('calm', quiet: 4.5, tags: ['shade']),
      _p('loud', quiet: 2.5, tags: ['clean']),
    ];
    expect(
      filterRecommended(ranked, RecommendedFilter.calm).map((p) => p.space.id),
      ['calm'],
    );
    expect(
      filterRecommended(ranked, RecommendedFilter.clean).map((p) => p.space.id),
      ['loud'],
    );
    final near = filterRecommended(
      ranked,
      RecommendedFilter.nearMe,
      distanceKm: (p) => p.space.id == 'loud' ? 1.0 : 9.0,
    );
    expect(near.map((p) => p.space.id), ['loud']);
  });
}
