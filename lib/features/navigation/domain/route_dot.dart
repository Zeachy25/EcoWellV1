import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/position_filter.dart';
import 'off_route.dart';
import 'route_models.dart';
import 'route_progress.dart';

/// Where to draw the user's blue dot on the directions screen, the way
/// Google Maps does it. Kept apart from the screen so it can be tested with
/// simulated GPS.
///
/// - The phone's own (fused) location is trusted. The dot shows it, with
///   the accuracy circle around it.
/// - Standing still, the dot rests on an anchor that only drifts slowly
///   toward the fixes, so GPS wander does not make it crawl. It starts
///   moving when the phone reports walking speed, or when the fixes leave
///   the anchor by more than the GPS error for a few fixes in a row.
/// - Moving, the fixes are lightly smoothed (position and velocity), so
///   one noisy fix cannot throw the dot sideways.
/// - The dot shows where the person really is, also on the route: Google's
///   own location provider snaps to roads only when driving, never when
///   walking or cycling (a person may walk on the other side of the
///   street). After "Start directions" ([predict]) the progress along the
///   route (banner, remaining distance, how much line is left) only goes
///   back for a real backtrack, not for GPS noise. [snapToLine] can still
///   put the dot on the line, as car navigation does.
/// - Between fixes the dot glides to the new position over the time the
///   fix took to arrive (about a second), so it moves continuously instead
///   of jumping once a second. On the line it glides along the line, so it
///   follows corners.
class RouteDot {
  RouteDot({
    required RouteInfo route,
    required LatLng position,
    required double accuracy,
    required DateTime now,
    this.snapToLine = false,
  }) : _route = route {
    _origin = position;
    _cosLat = math.cos(position.latitude * math.pi / 180);
    _anchor = const _Xy(0, 0);
    _history.add((now, _anchor));
    _restFixes.add(_anchor);
    _restSince = now;
    _accuracy = _safeAccuracy(accuracy);
    _drawnAccuracy = _accuracy;
    _anchorAccuracy = _accuracy;
    _lastFixAt = now;
    _smooth = _filter.update(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: _accuracy,
      time: now,
    );
    _dot = position;
    _from = position;
    _to = position;
    _glideStart = now;
    _retarget(now, glide: false, resetRoute: true);
  }

  RouteInfo _route;

  /// Draw the dot on the route line while following it (car style). Off
  /// for walking and cycling, like Google Maps.
  final bool snapToLine;
  final _offRoute = OffRouteTracker();

  // Only for the travel direction (cone and camera) and the debug readout.
  final _filter = PositionFilter();
  late FilteredFix _smooth;

  // Local metres around the first fix (x east, y north).
  late LatLng _origin;
  late double _cosLat;
  static const _metersPerDegree = 111194.93;

  late _Xy _anchor; // the estimate: resting point, or smoothed while moving
  final _history = <(DateTime, _Xy)>[]; // recent fixes, for stopping
  _Xy? _velocity; // m/s while moving (alpha-beta filter)
  bool _moving = false;
  int _outFixes = 0; // fixes in a row that left the anchor
  double _lastOutMeters = 0;
  double _anchorAccuracy = 50; // accuracy of the fix the resting point is from
  final _restFixes = <_Xy>[]; // fixes since the person stopped
  late DateTime _restSince; // when the person stopped

  /// After stopping, the dot may still settle onto the person for this
  /// long; then it holds while the phone is still.
  static const settlingTime = Duration(seconds: 15);
  int _slowFixes = 0; // fixes in a row that look like stopping

  double _accuracy = 0;
  double _drawnAccuracy = 0;
  double _lastReported = 0;
  double _off = 0;
  double? _meters; // along the route while the dot is on the line
  bool _snapped = false;
  bool _onLine = false;
  late DateTime _lastFixAt;
  RouteProgress? _progress;
  bool _frozen = false;
  bool _predict = false;

  // The glide between fixes.
  late LatLng _dot;
  late LatLng _from;
  late LatLng _to;
  double? _fromMeters; // gliding along the line when both are set
  double? _toMeters;
  late DateTime _glideStart;
  double _glideSeconds = 1;

  /// After "Start directions": progress along the route only moves forward
  /// (except for a real backtrack). Before it (the preview) it follows the
  /// plain projection.
  bool get predict => _predict;
  set predict(bool value) {
    if (value == _predict) return;
    _predict = value;
    _retarget(_lastFixAt, glide: true, now: DateTime.now());
  }

  /// From the accelerometer (`StillnessDetector`): true = the phone is
  /// still, false = carried by someone walking, null = unknown. Only a
  /// hint, never a lock: "walking" lets the dot start after a small move,
  /// "still" needs a bigger move and stops it sooner, but the GPS moving
  /// far enough always moves the dot. The screen leaves it null for
  /// cycling.
  bool? deviceStill;

  /// The drawn dot.
  LatLng get dot => _dot;

  /// Following the route (not off on another street).
  bool get onRoute => _offRoute.onRoute;

  /// The dot is drawn on the route line ([snapToLine], started, on route).
  bool get snapped => _snapped;

  /// Progress is held on the route (started and following it).
  bool get onLine => _onLine;
  bool get moving => _moving;
  RouteInfo get route => _route;

  /// The dot's progress along the route (banner, remaining distance).
  RouteProgress get progress => _progress!;

  /// Metres from the line, for rerouting.
  double get offRouteMeters => _off;

  /// Accuracy circle radius in metres, eased so it grows and shrinks
  /// smoothly like Google Maps' circle.
  double get drawnAccuracy => _drawnAccuracy;

  // For the debug readout.
  double get filteredSpeed => _smooth.speed;
  double get reportedSpeed => _lastReported;
  double get accuracy => _accuracy;
  double get speed {
    final v = _velocity;
    return v == null ? 0 : math.sqrt(v.x * v.x + v.y * v.y);
  }

  /// Travel direction while clearly moving, else null.
  double? get course {
    final v = _velocity;
    if (!_moving || v == null) return null;
    final s = math.sqrt(v.x * v.x + v.y * v.y);
    if (s < 0.6) return _smooth.speed >= 0.8 ? _smooth.course : null;
    final d = math.atan2(v.x, v.y) * 180 / math.pi;
    return d < 0 ? d + 360 : d;
  }

  /// How far the fixes must leave the resting point before the dot moves:
  /// about the GPS error itself, so standing wander does not move it.
  static double moveThreshold(double accuracy, {bool? deviceStill}) =>
      switch (deviceStill) {
        false => math.max(3.0, accuracy * 0.4), // steps felt: move soon
        // Phone still: hold the dot. Indoors the phone's own location
        // jumps 10 m and more while it claims ±3 m, so only a big, lasting
        // move counts (when the person really starts walking the sensor
        // says so within a second or two and this no longer applies).
        true => math.max(15.0, accuracy * 3),
        null => math.max(6.0, accuracy * 0.7),
      };

  /// Moving counts as stopped when the fixes moved less than this over the
  /// last [_stopWindow].
  static double stopMeters(double accuracy) => math.max(2.0, accuracy * 0.25);
  static const _stopWindow = Duration(seconds: 4);

  /// A small backward step along the route shorter than this is GPS noise;
  /// the dot waits instead of sliding back.
  static double backtrackMeters(double accuracy) => math.max(15, accuracy);

  /// A new route (reroute, other travel mode, moved pin). The dot glides to
  /// its place on the new line.
  void setRoute(RouteInfo route) {
    _route = route;
    _meters = null;
    _offRoute.reset(onRoute: true);
    _retarget(_lastFixAt, glide: true, now: DateTime.now(), resetRoute: true);
  }

  /// Arrived: no more fixes come, so the dot stops where it is.
  void freeze() {
    _frozen = true;
    _moving = false;
    _velocity = null;
    _from = _dot;
    _to = _dot;
    _fromMeters = null;
    _toMeters = null;
  }

  /// One GPS fix. [now] is when it arrived (the clock [tick] uses).
  ///
  /// [speedAccuracy] is the phone's accuracy for [reportedSpeed]; 0 with a
  /// speed of 0 means the fix carries no speed (Wi-Fi or cell positioning).
  void onFix({
    required double latitude,
    required double longitude,
    required double accuracy,
    required double reportedSpeed,
    required DateTime now,
    double speedAccuracy = 0,
  }) {
    if (_frozen) return;
    final acc = _safeAccuracy(accuracy);
    final gap = math.max(
      0.3,
      now.difference(_lastFixAt).inMilliseconds / 1000.0,
    );
    _accuracy = acc;
    _lastReported = reportedSpeed.isFinite ? math.max(0, reportedSpeed) : 0;
    _smooth = _filter.update(
      latitude: latitude,
      longitude: longitude,
      accuracy: acc,
      time: now,
    );

    final fix = _toXy(LatLng(latitude, longitude));
    // Many phones report a speed of 0 for every fix, even while walking, so
    // 0 means "unknown": only a real positive speed counts as evidence.
    final sa = speedAccuracy.isFinite ? speedAccuracy : 0.0;
    final phoneWalking = _lastReported >= math.max(0.7, sa);
    final phoneStopped = _lastReported > 0 && _lastReported < 0.3;
    final needed = switch (deviceStill) {
      false => 1,
      true => 3,
      null => 2,
    };
    _history.add((now, fix));
    while (_history.length > 2 &&
        now.difference(_history.first.$1) > const Duration(seconds: 6)) {
      _history.removeAt(0);
    }

    if (gap > 10) {
      // A long gap (tunnel, app in the background): start over here.
      _moving = false;
      _velocity = null;
      _anchor = fix;
      _anchorAccuracy = acc;
      _restFixes.clear();
      _restSince = now;
      _outFixes = 0;
      _slowFixes = 0;
      _history
        ..clear()
        ..add((now, fix));
    } else if (!_moving) {
      final j = moveThreshold(acc, deviceStill: deviceStill);
      final d = fix.distanceTo(_anchor);
      if (phoneWalking || d > 2 * j) {
        _outFixes = needed;
      } else if (d > j && (_outFixes == 0 || d >= _lastOutMeters - 0.5)) {
        // Walking keeps getting farther from the resting point; GPS wander
        // comes and goes.
        _outFixes++;
      } else {
        _outFixes = 0;
      }
      _lastOutMeters = d;
      if (_outFixes >= needed) {
        // Start moving. The smoothing starts halfway to the fix with the
        // speed the fixes suggest, so the dot does not leap to it.
        _moving = true;
        _slowFixes = 0;
        _restFixes.clear();
        final n = math.max(1, _outFixes);
        var v = (fix - _anchor) * (1 / (n * gap));
        v = v.capped(3);
        _anchor = _anchor + (fix - _anchor) * 0.5;
        _velocity = v;
      } else {
        // Standing: the dot sits on the middle (median) of the fixes since
        // the person stopped, and only moves when that middle has clearly
        // shifted. So it settles on where the person really is (also when
        // it stopped a few metres off, or the first fix was off) without
        // crawling after every wandering fix. Freezing it outright left it
        // stuck metres from the person.
        // It settles in the first seconds after stopping; after that,
        // while the phone is still, only a big shift of the middle moves it
        // (indoors the readings wander 10 m and more).
        _restFixes.add(fix);
        if (_restFixes.length > 30) _restFixes.removeAt(0);
        final settling = now.difference(_restSince) < settlingTime;
        final enough = settling ? 5 : 10;
        if (_restFixes.length >= enough) {
          final middle = _median(_restFixes);
          final settle = deviceStill == true
              ? (settling ? math.max(3.0, acc) : math.max(12.0, acc * 3))
              : math.max(2.0, acc * 0.7);
          if (middle.distanceTo(_anchor) > settle) _anchor = middle;
        }
        _anchorAccuracy = math.min(_anchorAccuracy, acc);
      }
    } else {
      // Alpha-beta filter: predict with the velocity, then correct.
      final v = _velocity ?? const _Xy(0, 0);
      final predicted = _anchor + v * gap;
      final r = fix - predicted;
      final a = acc <= 10 ? 0.45 : (acc <= 25 ? 0.35 : 0.25);
      _anchor = predicted + r * a;
      _velocity = (v + r * (0.2 / gap)).capped(8);

      // Stopping: the phone says so, or the fixes barely moved lately.
      final looksStopped =
          !phoneWalking &&
          (phoneStopped ||
              deviceStill == true ||
              (deviceStill != false &&
                  _movedLately(now) < stopMeters(acc)));
      _slowFixes = looksStopped ? _slowFixes + 1 : 0;
      if (_slowFixes >= 2) {
        _moving = false;
        _restFixes
          ..clear()
          ..add(fix);
        _restSince = now;
        _anchorAccuracy = acc;
        _velocity = null;
        _outFixes = 0;
      }
    }
    _retarget(now, glide: true, gap: gap);
    _lastFixAt = now;
  }

  /// The middle of [points], per axis (one wild fix cannot pull it).
  static _Xy _median(List<_Xy> points) {
    double mid(List<double> v) {
      v.sort();
      final n = v.length;
      return n.isOdd ? v[n ~/ 2] : (v[n ~/ 2 - 1] + v[n ~/ 2]) / 2;
    }

    return _Xy(
      mid([for (final p in points) p.x]),
      mid([for (final p in points) p.y]),
    );
  }

  /// Straight-line metres between the newest fix and the one about
  /// [_stopWindow] ago. Infinite until there is that much history.
  double _movedLately(DateTime now) {
    if (_history.length < 2) return double.infinity;
    final newest = _history.last.$2;
    for (var i = _history.length - 2; i >= 0; i--) {
      if (now.difference(_history[i].$1) >= _stopWindow) {
        return newest.distanceTo(_history[i].$2);
      }
    }
    return double.infinity;
  }

  /// Works out where the dot should be from the current estimate and starts
  /// the glide there.
  void _retarget(
    DateTime fixAt, {
    required bool glide,
    double gap = 1,
    DateTime? now,
    bool resetRoute = false,
  }) {
    final start = now ?? fixAt;
    final wasSnapped = _snapped;
    final wasOnLine = _onLine;
    // Where the drawn dot is along the line, measured before the progress
    // moves on (it is the search hint).
    final drawnMeters = wasSnapped && !resetRoute ? _drawnMeters() : null;
    final estimate = _toLatLng(_anchor);
    final measured = computeProgress(
      _route,
      estimate,
      hintSegment: resetRoute ? null : _progress?.snap.segmentIndex,
    );
    _off = measured.offRouteMeters;
    if (resetRoute) {
      _offRoute.reset(
        onRoute: _off <= OffRouteTracker.leaveMeters(_accuracy),
      );
    } else {
      _offRoute.update(_off, _accuracy);
    }

    _onLine = _predict && _offRoute.onRoute && _route.points.length >= 2;
    _snapped = _onLine && snapToLine;
    if (_onLine) {
      var m = measured.traveledMeters;
      final held = _meters;
      if (wasOnLine && !resetRoute && held != null && m < held) {
        // Back along the line: only for a real backtrack.
        if (held - m < backtrackMeters(_accuracy)) m = held;
      }
      _meters = m;
      _progress = progressAtDistance(_route, m, offRouteMeters: _off);
    } else {
      _meters = null;
      _progress = measured;
    }

    final LatLng target = _snapped
        ? pointAtDistance(_route, _meters!).point
        : estimate;
    _from = _dot;
    _to = target;
    // Along the line only when the dot is already on it (else it would jump).
    _fromMeters = _snapped ? drawnMeters : null;
    _toMeters = _snapped ? _meters : null;
    _glideStart = start;
    _glideSeconds = glide ? gap.clamp(0.3, 1.5).toDouble() : 0;
    if (!glide) _dot = target;
  }

  double? _drawnMeters() {
    if (_route.points.length < 2) return null;
    return computeProgress(
      _route,
      _dot,
      hintSegment: _progress?.snap.segmentIndex,
    ).traveledMeters;
  }

  /// One frame of [dt] seconds. Returns true when the drawn dot (or the
  /// circle) changed enough to redraw.
  bool tick(double dt, DateTime now) {
    if (dt <= 0) return false;
    final circleBefore = _drawnAccuracy;
    _drawnAccuracy +=
        (_accuracy - _drawnAccuracy) * (1 - math.exp(-dt / 0.4));

    final elapsed = now.difference(_glideStart).inMicroseconds / 1e6;
    final f = _glideSeconds <= 0
        ? 1.0
        : (elapsed / _glideSeconds).clamp(0.0, 1.0).toDouble();

    final fromM = _fromMeters;
    final toM = _toMeters;
    final LatLng next;
    if (fromM != null && toM != null) {
      next = pointAtDistance(_route, fromM + (toM - fromM) * f).point;
    } else {
      next = LatLng(
        _from.latitude + (_to.latitude - _from.latitude) * f,
        _from.longitude + (_to.longitude - _from.longitude) * f,
      );
    }
    final moved = Geolocator.distanceBetween(
      _dot.latitude,
      _dot.longitude,
      next.latitude,
      next.longitude,
    );
    final circleMoved = (circleBefore - _drawnAccuracy).abs() >= 0.2;
    if (moved < 0.02 && !circleMoved) return false;
    _dot = next;
    return true;
  }

  static double _safeAccuracy(double a) =>
      a.isFinite && a > 0 ? a.clamp(3.0, 150.0).toDouble() : 10;

  _Xy _toXy(LatLng p) => _Xy(
    (p.longitude - _origin.longitude) * _metersPerDegree * _cosLat,
    (p.latitude - _origin.latitude) * _metersPerDegree,
  );

  LatLng _toLatLng(_Xy p) => LatLng(
    _origin.latitude + p.y / _metersPerDegree,
    _origin.longitude + p.x / (_metersPerDegree * _cosLat),
  );
}

/// A point or velocity in local metres (x east, y north).
class _Xy {
  const _Xy(this.x, this.y);
  final double x;
  final double y;

  _Xy operator +(_Xy o) => _Xy(x + o.x, y + o.y);
  _Xy operator -(_Xy o) => _Xy(x - o.x, y - o.y);
  _Xy operator *(double k) => _Xy(x * k, y * k);

  double get length => math.sqrt(x * x + y * y);
  double distanceTo(_Xy o) => (this - o).length;

  _Xy capped(double max) {
    final l = length;
    return l <= max ? this : this * (max / l);
  }
}
