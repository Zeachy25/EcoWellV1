import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'route_models.dart';

class RouteSnap {
  const RouteSnap({
    required this.point,
    required this.segmentIndex,
    required this.distanceMeters,
    required this.segmentFraction,
  });

  final LatLng point;
  final int segmentIndex;
  final double distanceMeters;
  final double segmentFraction;
}

/// Where the user is along the route.
class RouteProgress {
  const RouteProgress({
    required this.offRouteMeters,
    required this.traveledMeters,
    required this.remainingMeters,
    required this.stepIndex,
    required this.toNextMeters,
    required this.snap,
  });

  /// How far the user is from the route line.
  final double offRouteMeters;
  final double traveledMeters;
  final double remainingMeters;

  /// Index of the step the user is currently on.
  final int stepIndex;

  /// Meters until the end of the current step (the next maneuver).
  final double toNextMeters;

  final RouteSnap snap;
}

/// Projects [gps] onto the nearest segment of [route].
RouteSnap snapToRoute(LatLng gps, List<LatLng> route) {
  if (route.isEmpty) {
    return const RouteSnap(
      point: LatLng(0, 0),
      segmentIndex: 0,
      distanceMeters: 0,
      segmentFraction: 0,
    );
  }

  if (route.length == 1) {
    final only = route.first;
    return RouteSnap(
      point: only,
      segmentIndex: 0,
      distanceMeters: Geolocator.distanceBetween(
        gps.latitude,
        gps.longitude,
        only.latitude,
        only.longitude,
      ),
      segmentFraction: 0,
    );
  }

  const mLat = 110540.0;
  var bestDistance = double.infinity;
  var bestSeg = 0;
  var bestT = 0.0;
  var bestPoint = route.first;

  for (var i = 0; i < route.length - 1; i++) {
    final a = route[i];
    final b = route[i + 1];

    final midLat = (a.latitude + b.latitude) / 2;
    final mLng = math.max(
      1000.0,
      111320.0 * math.cos(midLat * math.pi / 180).abs(),
    );

    final ax = (a.longitude - gps.longitude) * mLng;
    final ay = (a.latitude - gps.latitude) * mLat;
    final bx = (b.longitude - gps.longitude) * mLng;
    final by = (b.latitude - gps.latitude) * mLat;
    final dx = bx - ax;
    final dy = by - ay;
    final len2 = dx * dx + dy * dy;

    final rawT = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
    final t = rawT.clamp(0.0, 1.0);

    final px = ax + t * dx;
    final py = ay + t * dy;
    final d = math.sqrt(px * px + py * py);

    if (d < bestDistance) {
      bestDistance = d;
      bestSeg = i;
      bestT = t;
      bestPoint = LatLng(
        a.latitude + t * (b.latitude - a.latitude),
        a.longitude + t * (b.longitude - a.longitude),
      );
    }
  }

  return RouteSnap(
    point: bestPoint,
    segmentIndex: bestSeg,
    distanceMeters: bestDistance,
    segmentFraction: bestT,
  );
}

/// Finds the closest point on the route to [gps] and measures progress.
RouteProgress computeProgress(RouteInfo route, LatLng gps) {
  final pts = route.points;

  if (pts.length < 2) {
    final snap = snapToRoute(gps, pts);
    return RouteProgress(
      offRouteMeters: 0,
      traveledMeters: 0,
      remainingMeters: 0,
      stepIndex: 0,
      toNextMeters: 0,
      snap: snap,
    );
  }

  final snap = snapToRoute(gps, pts);
  final segLen = route.cumulative[snap.segmentIndex + 1] -
      route.cumulative[snap.segmentIndex];
  final traveled =
      route.cumulative[snap.segmentIndex] + snap.segmentFraction * segLen;
  final remaining = math.max(0.0, route.polylineLength - traveled);

  var stepIdx = 0;
  for (var k = 0; k < route.steps.length; k++) {
    if (route.steps[k].startIndex <= snap.segmentIndex) {
      stepIdx = k;
    } else {
      break;
    }
  }

  var toNext = remaining;
  if (route.steps.isNotEmpty) {
    toNext = _distanceToStepEnd(route, route.steps[stepIdx], traveled);
  }

  return RouteProgress(
    offRouteMeters: snap.distanceMeters,
    traveledMeters: traveled,
    remainingMeters: remaining,
    stepIndex: stepIdx,
    toNextMeters: toNext,
    snap: snap,
  );
}

double _distanceToStepEnd(RouteInfo route, RouteStep step, double traveled) {
  if (route.points.isEmpty) return 0;
  final endIndex = math.min(step.endIndex, route.points.length - 1);
  return math.max(0.0, route.cumulative[endIndex] - traveled);
}
