import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:ecowell/features/navigation/data/ors_routing_service.dart';
import 'package:ecowell/features/navigation/domain/route_models.dart';
import 'package:ecowell/features/navigation/domain/route_progress.dart';

RouteInfo _fakeRoute({
  required double distanceMeters,
  required int steps,
}) {
  return RouteInfo(
    points: const [
      LatLng(14.0, 121.0),
      LatLng(14.001, 121.001),
    ],
    distanceMeters: distanceMeters,
    durationSeconds: distanceMeters / 1.3,
    steps: [
      for (var i = 0; i < steps; i++)
        RouteStep(
          instruction: 'Step $i',
          distance: steps == 0 ? 0 : distanceMeters / steps,
          duration: 0,
          type: 6,
          startIndex: 0,
          endIndex: 1,
        ),
    ],
  );
}

void main() {
  group('snapToRoute', () {
    test('projects a GPS point onto the nearest segment', () {
      const start = LatLng(14.0, 121.0);
      const end = LatLng(14.0, 121.001);

      final snap = snapToRoute(
        const LatLng(14.0001, 121.0005),
        [start, end],
      );

      expect(snap.segmentIndex, 0);
      expect(snap.point.latitude, closeTo(14.0, 1e-8));
      expect(snap.distanceMeters, lessThan(20));
    });
  });

  group('computeProgress', () {
    test('keeps the current step and measures to its own waypoint', () {
      final p0 = LatLng(14.0, 121.0);
      final p1 = LatLng(14.0, 121.0002);
      final p2 = LatLng(14.0, 121.0004);

      final route = RouteInfo(
        points: [p0, p1, p2],
        distanceMeters: 40,
        durationSeconds: 60,
        steps: [
          RouteStep(
            instruction: 'Head east',
            distance: 20,
            duration: 30,
            type: 6,
            startIndex: 0,
            endIndex: 1,
          ),
          RouteStep(
            instruction: 'Turn left',
            distance: 20,
            duration: 30,
            type: 0,
            startIndex: 1,
            endIndex: 2,
          ),
        ],
      );

      final mid = computeProgress(route, const LatLng(14.0, 121.0001));
      expect(mid.stepIndex, 0);
      expect(mid.toNextMeters, lessThan(15));

      final near = computeProgress(route, const LatLng(14.0, 121.00031));
      expect(near.stepIndex, 1);
    });
  });

  group('OrsRoutingService route selection', () {
    test('prefers fewer turns when distances are close', () {
      final zigzag = _fakeRoute(distanceMeters: 900, steps: 8);
      final mainRoad = _fakeRoute(distanceMeters: 950, steps: 2);

      expect(OrsRoutingService.turnPenaltyMeters, 40.0);
      expect(OrsRoutingService.scoreRoute(zigzag), 1220.0);
      expect(OrsRoutingService.scoreRoute(mainRoad), 1030.0);
      expect(
        OrsRoutingService.pickBestRoute(zigzag, mainRoad),
        same(mainRoad),
      );
    });
  });
}
