import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'run_models.dart';

/// A saved run's path laid out for the details and playback screens:
/// each point with how far and how long into the run it is.
///
/// Both are scaled to the run's saved totals, so the numbers here always
/// end exactly on the Distance and the moving time behind the average pace.
///
/// A stop (see [isStop]: a pause, standing still, an app restart) adds
/// neither time nor distance. Without that, a pause in km 3 was spread
/// over every split and made them all look slower.
class RunTimeline {
  RunTimeline._(this.points, this.meters, this.seconds);

  /// Fixes come every ~5 s while moving; only a longer gap can be a stop.
  static const gapLimit = Duration(seconds: 20);

  /// Slower than any walk (1.8 km/h).
  static const stopSpeedMps = 0.5;

  /// True when going [meters] in [gap] means the user stopped: a long gap
  /// with hardly any movement. A long gap with real movement (sparse GPS
  /// while walking) still counts.
  static bool isStop(double meters, Duration gap) {
    if (gap <= gapLimit) return false;
    return meters / (gap.inMilliseconds / 1000) < stopSpeedMps;
  }

  /// Builds the timeline, or null when the run has fewer than 2 points.
  static RunTimeline? of(RunRecord record) {
    final path = record.path;
    if (path.length < 2) return null;

    final rawMeters = <double>[0];
    final rawSeconds = <double>[0];
    for (var i = 1; i < path.length; i++) {
      final a = path[i - 1];
      final b = path[i];
      final gap = b.time.difference(a.time);
      final step = metersBetween(a.lat, a.lng, b.lat, b.lng);
      final stop = isStop(step, gap) || gap.isNegative;
      rawMeters.add(rawMeters.last + (stop ? 0 : step));
      rawSeconds.add(rawSeconds.last + (stop ? 0 : gap.inMilliseconds / 1000));
    }

    final moving = record.movingSeconds;
    final targetSeconds = moving != null && moving > 0
        ? moving
        : record.durationSeconds;
    final meterScale = rawMeters.last > 0
        ? record.distanceMeters / rawMeters.last
        : 0.0;
    final secondScale = rawSeconds.last > 0
        ? targetSeconds / rawSeconds.last
        : 0.0;

    return RunTimeline._(
      [for (final p in path) p.latLng],
      [for (final m in rawMeters) m * meterScale],
      [for (final s in rawSeconds) s * secondScale],
    );
  }

  final List<LatLng> points;

  /// Metres from the start at each point (last = the run's distance).
  final List<double> meters;

  /// Moving seconds from the start at each point (last = the run's moving
  /// time, or its total time for runs saved before moving time existed).
  final List<double> seconds;

  double get totalMeters => meters.last;
  double get totalSeconds => seconds.last;

  /// Where the runner was [fraction] (0..1) of the way along the route.
  RoutePosition at(double fraction) {
    final f = fraction.clamp(0.0, 1.0);
    final target = totalMeters * f;
    // Binary search for the first point at or past [target].
    var lo = 1;
    var hi = meters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (meters[mid] < target) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final i = lo;
    final span = meters[i] - meters[i - 1];
    final t = span <= 0 ? 1.0 : ((target - meters[i - 1]) / span).clamp(0.0, 1.0);
    final a = points[i - 1];
    final b = points[i];
    return RoutePosition(
      index: i,
      point: LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      ),
      meters: target,
      seconds: seconds[i - 1] + (seconds[i] - seconds[i - 1]) * t,
    );
  }

  /// The path from the start up to [position] (for the drawn line).
  List<LatLng> pathTo(RoutePosition position) => [
    ...points.take(position.index),
    position.point,
  ];

  /// Pace for each whole kilometre, plus the last part if over 50 m.
  List<RunSplit> splits() {
    final result = <RunSplit>[];
    var fromMeters = 0.0;
    var fromSeconds = 0.0;
    var km = 1;
    while (km * 1000.0 <= totalMeters) {
      final s = _secondsAt(km * 1000.0);
      result.add(RunSplit(number: km, km: 1, seconds: s - fromSeconds));
      fromMeters = km * 1000.0;
      fromSeconds = s;
      km++;
    }
    final rest = totalMeters - fromMeters;
    if (rest >= 50) {
      result.add(
        RunSplit(
          number: km,
          km: rest / 1000,
          seconds: totalSeconds - fromSeconds,
        ),
      );
    }
    return result;
  }

  double _secondsAt(double targetMeters) =>
      at(totalMeters == 0 ? 0 : targetMeters / totalMeters).seconds;
}

class RoutePosition {
  const RoutePosition({
    required this.index,
    required this.point,
    required this.meters,
    required this.seconds,
  });

  /// The path point just after [point].
  final int index;
  final LatLng point;
  final double meters;
  final double seconds;
}

/// One split: [km] is its length, 1 for a whole kilometre or the part
/// left at the end (0.12).
class RunSplit {
  const RunSplit({
    required this.number,
    required this.km,
    required this.seconds,
  });

  /// 1 for the first kilometre, 2 for the second, ...
  final int number;
  final double km;
  final double seconds;

  bool get isWholeKm => km >= 1;

  /// Seconds per kilometre for this split.
  int get paceSecondsPerKm => (seconds / km).round();
}

/// Bounds of [points], at least [minSpan] degrees each way so a very short
/// run still gets a street-sized view.
LatLngBounds routeBounds(List<LatLng> points, {double minSpan = 0.0015}) {
  var south = points.first.latitude;
  var north = south;
  var west = points.first.longitude;
  var east = west;
  for (final p in points) {
    if (p.latitude < south) south = p.latitude;
    if (p.latitude > north) north = p.latitude;
    if (p.longitude < west) west = p.longitude;
    if (p.longitude > east) east = p.longitude;
  }
  if (north - south < minSpan) {
    final mid = (north + south) / 2;
    south = mid - minSpan / 2;
    north = mid + minSpan / 2;
  }
  if (east - west < minSpan) {
    final mid = (east + west) / 2;
    west = mid - minSpan / 2;
    east = mid + minSpan / 2;
  }
  return LatLngBounds(
    southwest: LatLng(south, west),
    northeast: LatLng(north, east),
  );
}

/// The route to show on a shared post. With [hideEnds], the first and last
/// [trimMeters] are cut off so the start and finish (often home) are not
/// shown. Returns at most [maxPoints] points, or an empty list when too
/// little is left to draw (a run shorter than about twice [trimMeters]).
List<LatLng> shareableRoute(
  List<LatLng> points, {
  bool hideEnds = true,
  double trimMeters = 200,
  int maxPoints = 300,
}) {
  if (points.length < 2) return const [];
  var route = points;
  if (hideEnds) {
    final cumulative = <double>[0];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      cumulative.add(
        cumulative.last +
            metersBetween(a.latitude, a.longitude, b.latitude, b.longitude),
      );
    }
    final total = cumulative.last;
    // Keep at least 100 m of route, or show nothing.
    if (total - 2 * trimMeters < 100) return const [];
    final from = trimMeters;
    final to = total - trimMeters;
    LatLng pointAt(double target) {
      var i = 1;
      while (i < cumulative.length - 1 && cumulative[i] < target) {
        i++;
      }
      final span = cumulative[i] - cumulative[i - 1];
      final t = span <= 0 ? 0.0 : (target - cumulative[i - 1]) / span;
      final a = points[i - 1];
      final b = points[i];
      return LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
    }

    route = [
      pointAt(from),
      for (var i = 0; i < points.length; i++)
        if (cumulative[i] > from && cumulative[i] < to) points[i],
      pointAt(to),
    ];
  }
  if (route.length <= maxPoints) return route;
  final step = (route.length / maxPoints).ceil();
  return [
    for (var i = 0; i < route.length; i += step) route[i],
    if ((route.length - 1) % step != 0) route.last,
  ];
}
