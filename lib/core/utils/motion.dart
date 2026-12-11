// Telling real walking from GPS drift, shared by Quick Run and directions.
//
// The filtered speed comes from `PositionFilter` (smoothed fixes); the
// reported speed is the phone's own for the fix. Standing still, phones
// often report 0.3-1.0 m/s and the raw fixes wander by metres, so neither
// is enough alone.

import 'dart:collection';
import 'dart:math' as math;

/// Filtered speed (m/s) above which the user counts as moving.
const movingFilteredSpeed = 0.8;

/// True when the user is really moving. The filtered speed decides; a
/// phone-reported speed of 1 m/s or more counts when the filter at least
/// sees some movement. Phones that always report 0 still work through the
/// filtered speed.
bool isMovingNow({
  required double filteredSpeed,
  required double reportedSpeed,
}) =>
    filteredSpeed >= movingFilteredSpeed ||
    (reportedSpeed.isFinite && reportedSpeed >= 1.0 && filteredSpeed >= 0.4);

/// Tells from the accelerometer whether the phone is being carried by a
/// walking person or is still (held, on a table, in a standing person's
/// hand).
///
/// GPS alone cannot: indoors or near buildings a phone can claim +-4 m and
/// still drift 10 m in a few seconds, with no speed reported, which looks
/// exactly like slow walking. Walking shakes the phone with every step
/// (about 1-3 m/s² of acceleration); a phone held still stays well under
/// 0.3 m/s².
///
/// Feed it the raw accelerometer with [addWithGravity]: it uses only the
/// strength of the shaking, so tilting the phone does not count. (Android's ready-made "linear acceleration" sensor sends only
/// zeros on some phones, which looked like a phone lying still while the
/// person walked.) [add] takes gravity-free values directly. It looks at
/// the last [window] and switches with a gap between the two thresholds, so
/// it does not flicker.
class StillnessDetector {
  StillnessDetector({this.window = const Duration(seconds: 2)});

  final Duration window;

  /// Above this RMS (m/s²) the phone is being carried by someone walking.
  static const walkingRms = 0.6;

  /// Below this RMS the phone counts as still.
  static const stillRms = 0.3;

  final _samples = ListQueue<(DateTime, double)>();
  double _sumSquares = 0;
  bool? _still;
  DateTime? _last;

  /// True still, false walking, null unknown (no sensor, or no samples in
  /// the last [window]).
  bool? stillAt(DateTime now) {
    final last = _last;
    if (last == null || now.difference(last) > window) return null;
    // Exactly nothing: a sensor that sends zeros (or a constant), not a
    // still phone. A real sensor always has a little noise.
    final r = rms;
    if (r == null || r < deadSensorRms) return null;
    return _still;
  }

  /// Below this the readings are a dead sensor, not a still phone.
  static const deadSensorRms = 0.003;

  // Slow average of the raw strength (gravity, about 9.8) for
  // [addWithGravity].
  double? _gravity;
  DateTime? _lastRaw;

  /// One raw accelerometer sample (with gravity). Uses the strength of the
  /// acceleration minus its slow average: gravity is always the same
  /// strength, so tilting or turning the phone in the hand changes nothing,
  /// while the bounce of steps does. (Taking gravity away per axis let a
  /// tilt of a few degrees look like walking.)
  void addWithGravity(double x, double y, double z, DateTime time) {
    final strength = math.sqrt(x * x + y * y + z * z);
    final gravity = _gravity, lastRaw = _lastRaw;
    _lastRaw = time;
    if (gravity == null || lastRaw == null) {
      _gravity = strength;
      return;
    }
    final dt = time.difference(lastRaw).inMicroseconds / 1e6;
    final a = dt <= 0 ? 0.0 : 1 - math.exp(-dt / 1.0);
    _gravity = gravity + (strength - gravity) * a;
    add(strength - _gravity!, 0, 0, time);
  }

  /// Root mean square of the acceleration in the window (for the debug
  /// readout), or null without samples.
  double? get rms =>
      _samples.isEmpty ? null : math.sqrt(_sumSquares / _samples.length);

  void add(double x, double y, double z, DateTime time) {
    final squared = x * x + y * y + z * z;
    _samples.addLast((time, squared));
    _sumSquares += squared;
    _last = time;
    while (_samples.isNotEmpty &&
        time.difference(_samples.first.$1) > window) {
      _sumSquares -= _samples.removeFirst().$2;
    }
    // Need about half a window of samples before deciding.
    if (time.difference(_samples.first.$1) < window ~/ 2) return;
    final r = math.sqrt(math.max(0, _sumSquares) / _samples.length);
    final was = _still;
    if (was == null) {
      _still = r < (stillRms + walkingRms) / 2;
    } else if (was && r > walkingRms) {
      _still = false;
    } else if (!was && r < stillRms) {
      _still = true;
    }
  }
}
