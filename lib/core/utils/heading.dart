import 'dart:math' as math;

/// Where the "you are facing" cone points and how wide it is, Google Maps
/// style: the phone's compass when it has a recent reading, otherwise the
/// route direction (on the route) or the GPS travel direction.

/// A compass reading older than this is not used (sensor stopped, app was
/// in the background).
const compassMaxAge = Duration(seconds: 1);

/// Degrees from north for the cone, or null when nothing is known yet.
double? coneHeading({
  required double? compass,
  required Duration? compassAge,
  required double? routeBearing,
  required double? gpsCourse,
}) {
  if (compass != null && compassAge != null && compassAge <= compassMaxAge) {
    return normalizeDegrees(compass);
  }
  return routeBearing ?? gpsCourse;
}

/// Half of the cone's opening angle. The compass reports its error as
/// +-15, 30 or 45 degrees, or nothing when it needs calibration; a wider
/// cone tells the person the direction is less certain. Without a compass
/// (route or GPS direction) the cone is medium wide.
double coneHalfAngle({required bool fromCompass, double? accuracyDegrees}) {
  if (!fromCompass) return 35;
  return (accuracyDegrees ?? 60).clamp(20.0, 60.0).toDouble();
}

/// 0 <= result < 360.
double normalizeDegrees(double d) {
  final r = d % 360;
  return r < 0 ? r + 360 : r;
}

/// Signed difference [to] - [from], the short way round (-180..180].
double shortestTurn(double from, double to) {
  var diff = (to - from) % 360;
  if (diff > 180) diff -= 360;
  if (diff <= -180) diff += 360;
  return diff;
}

/// Moves [current] toward [target] the short way, as a low-pass filter
/// with time constant [tau] seconds over a frame of [dt] seconds. Small
/// compass noise is smoothed out; a real turn follows within ~3 * tau.
double smoothHeading(double current, double target, double dt, double tau) {
  final k = 1 - math.exp(-dt / tau);
  return normalizeDegrees(current + shortestTurn(current, target) * k);
}
