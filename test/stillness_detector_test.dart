import 'dart:math' as math;

import 'package:ecowell/core/utils/motion.dart';
import 'package:flutter_test/flutter_test.dart';

final _t0 = DateTime(2026, 12, 5, 7);

/// Feeds [seconds] of 50 Hz samples from [accel] (m/s² at time t).
void _feed(
  StillnessDetector d,
  double fromSecond,
  double seconds,
  double Function(double t) accel,
) {
  for (var i = 0; i < seconds * 50; i++) {
    final t = fromSecond + i / 50;
    final a = accel(t);
    d.add(a, a * 0.5, a * 0.3, _t0.add(Duration(microseconds: (t * 1e6).round())));
  }
}

DateTime _at(double second) =>
    _t0.add(Duration(microseconds: (second * 1e6).round()));

void main() {
  final r = math.Random(1);
  double handNoise(double _) => (r.nextDouble() * 2 - 1) * 0.15;
  double walking(double t) => 2.0 * math.sin(2 * math.pi * 1.8 * t);

  test('unknown until there are samples', () {
    final d = StillnessDetector();
    expect(d.stillAt(_t0), isNull);
    _feed(d, 0, 0.3, handNoise); // not enough yet
    expect(d.stillAt(_at(0.3)), isNull);
  });

  test('a phone held still is still', () {
    final d = StillnessDetector();
    _feed(d, 0, 3, handNoise);
    expect(d.stillAt(_at(3)), isTrue);
  });

  test('walking steps are not still', () {
    final d = StillnessDetector();
    _feed(d, 0, 3, walking);
    expect(d.stillAt(_at(3)), isFalse);
  });

  test('switches from walking to still within about two seconds', () {
    final d = StillnessDetector();
    _feed(d, 0, 4, walking);
    _feed(d, 4, 2.5, handNoise);
    expect(d.stillAt(_at(6.5)), isTrue);
  });

  test('a single bump does not count as walking', () {
    final d = StillnessDetector();
    _feed(d, 0, 3, handNoise);
    _feed(d, 3, 0.1, (_) => 3); // phone tapped or shifted in the hand
    _feed(d, 3.1, 1, handNoise);
    expect(d.stillAt(_at(4.1)), isTrue);
  });

  test('no samples for a while means unknown again', () {
    final d = StillnessDetector();
    _feed(d, 0, 3, handNoise);
    expect(d.stillAt(_at(10)), isNull);
  });
}
