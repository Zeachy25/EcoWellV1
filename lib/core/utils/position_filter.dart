import 'dart:math' as math;

/// A smoothed GPS position with its estimated speed.
class FilteredFix {
  const FilteredFix({
    required this.latitude,
    required this.longitude,
    required this.speed,
    this.velocityNorth = 0,
    this.velocityEast = 0,
  });

  final double latitude;
  final double longitude;

  /// Estimated ground speed in m/s. Near 0 while standing still, even when
  /// the raw fixes wander by several metres.
  final double speed;

  /// The speed split into north and east (m/s).
  final double velocityNorth;
  final double velocityEast;

  /// Direction of travel in degrees from north (0..360).
  double get course {
    final d = math.atan2(velocityEast, velocityNorth) * 180 / math.pi;
    return d < 0 ? d + 360 : d;
  }

  /// Where the estimate will be after [seconds] at the current velocity.
  ({double latitude, double longitude}) ahead(double seconds) {
    const m = PositionFilter._metersPerDegree;
    return (
      latitude: latitude + velocityNorth * seconds / m,
      longitude:
          longitude +
          velocityEast * seconds / (m * math.cos(latitude * math.pi / 180)),
    );
  }
}

/// Smooths GPS fixes with a constant-velocity Kalman filter (north and east
/// handled separately, in metres around the first fix).
///
/// Each fix is trusted according to its reported accuracy: a 5 m fix moves
/// the estimate a lot, a 25 m fix only a little. Standing still, the
/// wandering of the raw fixes averages out and the speed stays near zero;
/// walking or running, the estimate follows within a second or two.
class PositionFilter {
  PositionFilter({
    this.accelerationNoise = 0.3,
    this.maxGap = const Duration(seconds: 10),
  });

  /// How quickly the speed is allowed to change (m/s²). Small values give a
  /// calmer estimate; walking and running rarely change speed faster. 0.3
  /// was tuned on simulated 10-15 m GPS noise: standing still stays under
  /// ~0.6 m/s, walking and running speeds are found within ~0.2 m/s.
  final double accelerationNoise;

  /// A longer gap between fixes (pause, tunnel, app in background) starts
  /// over instead of predicting across it.
  final Duration maxGap;

  static const _metersPerDegree = 111194.93;

  double? _lat0;
  double? _lng0;
  double _cosLat0 = 1;
  DateTime? _time;
  final _north = _Axis();
  final _east = _Axis();

  bool get hasFix => _time != null;

  /// Forgets everything; the next fix starts a new estimate.
  void reset() {
    _time = null;
    _lat0 = null;
    _lng0 = null;
  }

  FilteredFix update({
    required double latitude,
    required double longitude,
    required double accuracy,
    required DateTime time,
  }) {
    // Never trust a fix more than ~3 m, or a missing accuracy at all.
    final acc = accuracy.isFinite && accuracy > 0 ? math.max(accuracy, 3) : 30;
    final variance = (acc * acc).toDouble();

    final last = _time;
    if (last == null || time.difference(last) > maxGap || _lat0 == null) {
      _lat0 = latitude;
      _lng0 = longitude;
      _cosLat0 = math.cos(latitude * math.pi / 180);
      _north.start(0, variance);
      _east.start(0, variance);
      _time = time;
      return FilteredFix(latitude: latitude, longitude: longitude, speed: 0);
    }

    final dt = time.difference(last).inMicroseconds / 1e6;
    if (dt > 0) {
      _north.predict(dt, accelerationNoise);
      _east.predict(dt, accelerationNoise);
      _time = time;
    }
    _north.correct((latitude - _lat0!) * _metersPerDegree, variance);
    _east.correct(
      (longitude - _lng0!) * _metersPerDegree * _cosLat0,
      variance,
    );

    return FilteredFix(
      latitude: _lat0! + _north.p / _metersPerDegree,
      longitude: _lng0! + _east.p / (_metersPerDegree * _cosLat0),
      speed: math.sqrt(_north.v * _north.v + _east.v * _east.v),
      velocityNorth: _north.v,
      velocityEast: _east.v,
    );
  }
}

/// One axis: position p (m), velocity v (m/s), covariance [[a, b], [b, c]].
class _Axis {
  double p = 0;
  double v = 0;
  double a = 0;
  double b = 0;
  double c = 0;

  /// Initial speed uncertainty: about 2 m/s.
  static const _speedVariance = 4.0;

  void start(double position, double variance) {
    p = position;
    v = 0;
    a = variance;
    b = 0;
    c = _speedVariance;
  }

  void predict(double dt, double q) {
    p += v * dt;
    final q2 = q * q;
    final dt2 = dt * dt;
    a += 2 * dt * b + dt2 * c + q2 * dt2 * dt2 / 4;
    b += dt * c + q2 * dt2 * dt / 2;
    c += q2 * dt2;
  }

  void correct(double z, double r) {
    final s = a + r;
    final k0 = a / s;
    final k1 = b / s;
    final y = z - p;
    p += k0 * y;
    v += k1 * y;
    final a0 = a;
    final b0 = b;
    a = (1 - k0) * a0;
    b = (1 - k0) * b0;
    c -= k1 * b0;
  }
}
