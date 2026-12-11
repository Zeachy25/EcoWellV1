import 'dart:math' as math;

import 'package:ecowell/core/utils/position_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

const _metersPerDegree = 111194.93;
const _lat0 = 6.9551;
const _lng0 = 126.2166;
final _t0 = DateTime(2026, 12, 4, 6);

/// Feeds one fix [north]/[east] metres from the start, [second] s in.
FilteredFix _feed(
  PositionFilter f,
  double north,
  double east,
  double second, {
  double accuracy = 15,
}) => f.update(
  latitude: _lat0 + north / _metersPerDegree,
  longitude:
      _lng0 + east / (_metersPerDegree * math.cos(_lat0 * math.pi / 180)),
  accuracy: accuracy,
  time: _t0.add(Duration(milliseconds: (second * 1000).round())),
);

double _metersFromStart(FilteredFix x) => Geolocator.distanceBetween(
  _lat0,
  _lng0,
  x.latitude,
  x.longitude,
);

/// GPS-like noise: up to about +-[size] m, the same every run.
double Function() _noise(int seed, double size) {
  final r = math.Random(seed);
  return () => (r.nextDouble() * 2 - 1) * size;
}

void main() {
  test('standing still: speed stays low and the position stays put', () {
    final f = PositionFilter();
    final n = _noise(1, 10);
    FilteredFix? x;
    var maxSpeed = 0.0;
    for (var s = 0; s < 120; s++) {
      x = _feed(f, n(), n(), s.toDouble());
      if (s >= 10) maxSpeed = math.max(maxSpeed, x.speed);
    }
    // Below the recorder's "moving" threshold (0.8 m/s).
    expect(maxSpeed, lessThan(0.8));
    expect(_metersFromStart(x!), lessThan(5));
  });

  test('walking: the speed is found within a few seconds', () {
    final f = PositionFilter();
    final n = _noise(2, 6);
    FilteredFix? x;
    for (var s = 0; s <= 30; s++) {
      x = _feed(f, 1.4 * s + n(), n(), s.toDouble(), accuracy: 8);
    }
    expect(x!.speed, closeTo(1.4, 0.4));
    expect(_metersFromStart(x), closeTo(42, 6));
  });

  test('running: follows 3.5 m/s', () {
    final f = PositionFilter();
    final n = _noise(3, 6);
    FilteredFix? x;
    for (var s = 0; s <= 30; s++) {
      x = _feed(f, n(), 3.5 * s + n(), s.toDouble(), accuracy: 8);
    }
    expect(x!.speed, closeTo(3.5, 0.6));
    expect(x.course, closeTo(90, 10)); // running east

    // One second ahead is about 3.5 m further east.
    final next = x.ahead(1);
    final gap = Geolocator.distanceBetween(
      x.latitude,
      x.longitude,
      next.latitude,
      next.longitude,
    );
    expect(gap, closeTo(x.speed, 0.01));
  });

  test('a poor fix moves the estimate less than a good one', () {
    final good = PositionFilter();
    final poor = PositionFilter();
    for (var s = 0; s < 10; s++) {
      _feed(good, 0, 0, s.toDouble(), accuracy: 5);
      _feed(poor, 0, 0, s.toDouble(), accuracy: 5);
    }
    final g = _feed(good, 20, 0, 10, accuracy: 5);
    final p = _feed(poor, 20, 0, 10, accuracy: 30);
    expect(_metersFromStart(p), lessThan(_metersFromStart(g)));
  });

  test('a long gap starts over at the new fix', () {
    final f = PositionFilter();
    _feed(f, 0, 0, 0);
    _feed(f, 1, 0, 1);
    final x = _feed(f, 500, 0, 300); // 5 minutes later, far away
    expect(_metersFromStart(x), closeTo(500, 2));
    expect(x.speed, 0);
  });
}
