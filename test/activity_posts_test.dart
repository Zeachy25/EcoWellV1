import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:ecowell/features/runs/domain/run_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// [count] points 100 m apart going north.
List<LatLng> _line(int count) => [
  for (var i = 0; i < count; i++)
    LatLng(6.95 + i * 100 / 111194.93, 126.21),
];

double _length(List<LatLng> pts) {
  var m = 0.0;
  for (var i = 1; i < pts.length; i++) {
    m += metersBetween(
      pts[i - 1].latitude,
      pts[i - 1].longitude,
      pts[i].latitude,
      pts[i].longitude,
    );
  }
  return m;
}

Map<String, dynamic> _post({Object? run, Object? quiet, Object? place}) => {
  'id': 'p1',
  'created_at': '2026-11-30T07:00:00Z',
  'author': {'id': 'u1', 'name': 'Maria'},
  'place_id': place,
  'place_name': place == null ? null : 'Mati Baywalk Park',
  'place_score': 4.5,
  'quiet_level': quiet,
  'photos': <String>[],
  'like_count': 0,
  'comment_count': 0,
  'liked_by_me': false,
  'likers': <Object>[],
  'run': run,
};

void main() {
  group('shareableRoute', () {
    test('cuts 200 m off each end', () {
      final full = _line(21); // 2 km
      final shared = shareableRoute(full);
      expect(_length(shared), closeTo(1600, 1));
      expect(
        metersBetween(
          full.first.latitude,
          full.first.longitude,
          shared.first.latitude,
          shared.first.longitude,
        ),
        closeTo(200, 1),
      );
      expect(
        metersBetween(
          full.last.latitude,
          full.last.longitude,
          shared.last.latitude,
          shared.last.longitude,
        ),
        closeTo(200, 1),
      );
    });

    test('a short run shows no route rather than giving its ends away', () {
      expect(shareableRoute(_line(5)), isEmpty); // 400 m
    });

    test('keeps the whole route when hiding is off', () {
      final full = _line(6);
      expect(shareableRoute(full, hideEnds: false), full);
    });

    test('long routes are thinned to the point limit', () {
      final shared = shareableRoute(_line(2000), maxPoints: 300);
      expect(shared.length, lessThanOrEqualTo(301));
    });
  });

  group('FeedPost', () {
    test('a run post: run numbers, route, named after the run', () {
      final p = FeedPost.fromJson(
        _post(
          run: {
            'type': 'run',
            'title': 'Afternoon Run',
            'distance_m': 3120,
            'duration_s': 1458,
            'route': [
              [6.95, 126.21],
              [6.951, 126.211],
            ],
          },
        ),
      );
      expect(p.hasPlace, isFalse);
      expect(p.placeName, 'Afternoon Run');
      expect(p.run!.isRun, isTrue);
      expect(p.run!.route, hasLength(2));
      expect(p.run!.paceSecondsPerKm, 467); // 7:47 /km
      expect(p.quietLevel, isNull);
    });

    test('a visit post carries its own quiet level', () {
      final p = FeedPost.fromJson(_post(place: 'g1', quiet: 4));
      expect(p.hasPlace, isTrue);
      expect(p.quietLevel, 4);
      expect(p.run, isNull);
    });

    test('a photo-only post has no quiet level, whatever the place average', () {
      final p = FeedPost.fromJson(_post(place: 'g1'));
      expect(p.quietLevel, isNull);
      expect(p.placeScore, 4.5); // still read, no longer shown
    });
  });
}
