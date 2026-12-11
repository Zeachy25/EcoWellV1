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
///
/// With [hintSegment] (the segment the user was last on) the search stays
/// near it first, 15 segments back and 40 ahead, so a route that loops back
/// past itself cannot make the dot jump to a far-away part of the line, and
/// a bend does not favour the part ahead. If nothing in that window is
/// close, it searches the whole route again (the user may have shortcut).
RouteSnap snapToRoute(LatLng gps, List<LatLng> route, {int? hintSegment}) {
  if (hintSegment != null && route.length > 2) {
    final from = math.max(0, hintSegment - 15);
    final to = math.min(route.length - 2, hintSegment + 40);
    final local = _snapRange(gps, route, from, to);
    if (local.distanceMeters <= 60) return local;
  }
  return _snapRange(gps, route, 0, route.length - 2);
}

RouteSnap _snapRange(LatLng gps, List<LatLng> route, int first, int last) {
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

  for (var i = first; i <= last; i++) {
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
RouteProgress computeProgress(
  RouteInfo route,
  LatLng gps, {
  int? hintSegment,
}) {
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

  final snap = snapToRoute(gps, pts, hintSegment: hintSegment);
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

/// The point [meters] along the route (clamped to its length) and the
/// segment it lies on. Used to place the dot from a distance estimate.
RouteSnap pointAtDistance(RouteInfo route, double meters) {
  final pts = route.points;
  final cum = route.cumulative;
  if (pts.isEmpty) {
    return const RouteSnap(
      point: LatLng(0, 0),
      segmentIndex: 0,
      distanceMeters: 0,
      segmentFraction: 0,
    );
  }
  if (pts.length == 1) {
    return RouteSnap(
      point: pts.first,
      segmentIndex: 0,
      distanceMeters: 0,
      segmentFraction: 0,
    );
  }
  final s = meters.clamp(0.0, cum.last).toDouble();
  var lo = 0;
  var hi = pts.length - 2;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (cum[mid] <= s) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  final segLen = cum[lo + 1] - cum[lo];
  final t = segLen <= 0 ? 0.0 : ((s - cum[lo]) / segLen).clamp(0.0, 1.0);
  final a = pts[lo];
  final b = pts[lo + 1];
  return RouteSnap(
    point: LatLng(
      a.latitude + t * (b.latitude - a.latitude),
      a.longitude + t * (b.longitude - a.longitude),
    ),
    segmentIndex: lo,
    distanceMeters: 0,
    segmentFraction: t,
  );
}

/// Progress for a dot that is [meters] along the route (no GPS projection).
RouteProgress progressAtDistance(
  RouteInfo route,
  double meters, {
  required double offRouteMeters,
}) {
  final pts = route.points;
  final snap = pointAtDistance(route, meters);
  if (pts.length < 2) {
    return RouteProgress(
      offRouteMeters: offRouteMeters,
      traveledMeters: 0,
      remainingMeters: 0,
      stepIndex: 0,
      toNextMeters: 0,
      snap: snap,
    );
  }
  final traveled = meters.clamp(0.0, route.polylineLength).toDouble();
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
    offRouteMeters: offRouteMeters,
    traveledMeters: traveled,
    remainingMeters: remaining,
    stepIndex: stepIdx,
    toNextMeters: toNext,
    snap: snap,
  );
}
