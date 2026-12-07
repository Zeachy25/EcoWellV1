import 'dart:math' as math;

/// Decides whether the dot follows the route line or the real position.
///
/// Leaving: more than max(20 m, accuracy) from the line for 2 fixes in a
/// row, or at once past max(40 m, 2 x accuracy). Returning: within
/// max(12 m, 0.75 x accuracy) for 2 fixes in a row. Needing two fixes and
/// the gap between "leave" and "return" keep the dot from flipping at the
/// edge; the old single 45 m+ margin kept the dot on the route for a
/// whole block after the person took a different street.
class OffRouteTracker {
  OffRouteTracker({this.onRoute = true});

  bool onRoute;
  int _outFixes = 0;
  int _inFixes = 0;

  static const fixesToSwitch = 2;

  static double leaveMeters(double accuracy) => math.max(20, accuracy);
  static double leaveAtOnceMeters(double accuracy) =>
      math.max(40, accuracy * 2);
  static double returnMeters(double accuracy) => math.max(12, accuracy * 0.75);

  /// Starts over, e.g. on a new route.
  void reset({required bool onRoute}) {
    this.onRoute = onRoute;
    _outFixes = 0;
    _inFixes = 0;
  }

  /// Feeds one fix [offMeters] from the line. Returns true when [onRoute]
  /// changed.
  bool update(double offMeters, double accuracy) {
    if (onRoute) {
      _inFixes = 0;
      if (offMeters > leaveAtOnceMeters(accuracy)) {
        _outFixes = fixesToSwitch;
      } else if (offMeters > leaveMeters(accuracy)) {
        _outFixes++;
      } else {
        _outFixes = 0;
      }
      if (_outFixes >= fixesToSwitch) {
        reset(onRoute: false);
        return true;
      }
    } else {
      _outFixes = 0;
      if (offMeters <= returnMeters(accuracy)) {
        _inFixes++;
      } else {
        _inFixes = 0;
      }
      if (_inFixes >= fixesToSwitch) {
        reset(onRoute: true);
        return true;
      }
    }
    return false;
  }
}
