import 'dart:math' as math;

import 'package:ecowell/features/navigation/domain/route_dot.dart';
import 'package:ecowell/features/navigation/domain/route_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

// A straight 400 m route going east, and a GPS simulator around it.
const _lat = 6.95;
const _lng0 = 126.21;
const _mPerDegLat = 111194.93;
final _mPerDegLng = _mPerDegLat * math.cos(_lat * math.pi / 180);

LatLng _at(double east, [double north = 0]) =>
    LatLng(_lat + north / _mPerDegLat, _lng0 + east / _mPerDegLng);

double _eastOf(LatLng p) => (p.longitude - _lng0) * _mPerDegLng;

final _route = RouteInfo(
  points: [for (var m = 0.0; m <= 400; m += 20) _at(m)],
  distanceMeters: 400,
  durationSeconds: 300,
  steps: const [],
);

double _dist(LatLng a, LatLng b) =>
    Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);

/// Runs [seconds] of one fix per second (with noise) and 60 frames per
/// second. Returns the drawn dot after every frame.
List<LatLng> _simulate(
  RouteDot dot, {
  required double Function(double t) trueEast,
  required double seconds,
  required double accuracy,
  required double noise,
  bool reportsSpeed = true,
  bool? deviceStill,
  int seed = 1,
}) {
  final random = math.Random(seed);
  double gauss() {
    final u = 1 - random.nextDouble();
    final v = random.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
  }

  final start = DateTime(2026, 1, 1, 8);
  final drawn = <LatLng>[];
  for (var frame = 1; frame <= seconds * 60; frame++) {
    final t = frame / 60;
    final now = start.add(Duration(microseconds: (t * 1e6).round()));
    if (frame % 60 == 0) {
      dot.deviceStill = deviceStill;
      final speed = (trueEast(t) - trueEast(t - 1)).abs();
      final p = _at(trueEast(t) + gauss() * noise, gauss() * noise);
      dot.onFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracy: accuracy,
        reportedSpeed: reportsSpeed
            ? math.max(0.0, speed + gauss() * 0.15)
            : 0,
        speedAccuracy: reportsSpeed ? 0.5 : 0,
        now: now,
      );
    }
    dot.tick(1 / 60, now);
    drawn.add(dot.dot);
  }
  return drawn;
}

RouteDot _dotAt(
  double east, {
  bool started = true,
  bool snapToLine = false,
}) => RouteDot(
  route: _route,
  position: _at(east),
  accuracy: 5,
  now: DateTime(2026, 1, 1, 8),
  snapToLine: snapToLine,
)..predict = started;

void main() {
  test('standing still: the dot rests instead of crawling', () {
    final dot = _dotAt(100);
    final drawn = _simulate(
      dot,
      trueEast: (_) => 100.0,
      seconds: 60,
      accuracy: 5,
      noise: 1.5,
    );
    var path = 0.0;
    for (var i = 1; i < drawn.length; i++) {
      path += _dist(drawn[i - 1], drawn[i]);
    }
    expect(path, lessThan(10));
    expect(_dist(drawn.last, _at(100)), lessThan(5));
    expect(dot.moving, isFalse);
  });

  test('walking: follows within a few metres and never jumps', () {
    final dot = _dotAt(20);
    final drawn = _simulate(
      dot,
      trueEast: (t) => 20 + 1.3 * t,
      seconds: 60,
      accuracy: 5,
      noise: 2,
    );
    // After the first seconds the dot keeps up (it glides ~1 s behind).
    final errors = [
      for (var i = 600; i < drawn.length; i++)
        (_eastOf(drawn[i]) - (20 + 1.3 * (i + 1) / 60)).abs(),
    ]..sort();
    expect(errors[errors.length ~/ 2], lessThan(4));
    for (var i = 1; i < drawn.length; i++) {
      // Never faster than 8 m/s on screen (no leaps).
      expect(_dist(drawn[i - 1], drawn[i]) * 60, lessThan(8));
    }
    expect(dot.onLine, isTrue);
    expect(dot.snapped, isFalse); // walking: never pulled onto the line
  });

  test('walking on a phone without speed still moves', () {
    final dot = _dotAt(20);
    final drawn = _simulate(
      dot,
      trueEast: (t) => 20 + 1.0 * t,
      seconds: 40,
      accuracy: 8,
      noise: 2,
      reportsSpeed: false,
    );
    expect(_eastOf(drawn.last), closeTo(60, 6));
  });

  test('a phone that reports no speed and feels "still" still moves', () {
    // Some phones send speed 0 with every fix, and a broken motion sensor
    // can claim the phone is still. The GPS moving far must still win.
    final dot = _dotAt(20);
    final drawn = _simulate(
      dot,
      trueEast: (t) => 20 + 1.2 * t,
      seconds: 40,
      accuracy: 5,
      noise: 2,
      reportsSpeed: false,
      deviceStill: true,
    );
    // It moves in steps (the "still" hint holds it), but it does move.
    expect(_eastOf(drawn.last), greaterThan(45));
  });

  test('steps felt by the accelerometer start the dot quickly', () {
    final dot = _dotAt(20);
    final drawn = _simulate(
      dot,
      trueEast: (t) => 20 + 1.2 * t,
      seconds: 6,
      accuracy: 5,
      noise: 1,
      reportsSpeed: false,
      deviceStill: false,
    );
    expect(dot.moving, isTrue);
    expect(_eastOf(drawn.last), greaterThan(22));
  });

  test('walking shows the real position beside the route; car style snaps',
      () {
    final walking = _dotAt(50);
    final car = _dotAt(50, snapToLine: true);
    final now = DateTime(2026, 1, 1, 8, 0, 5);
    for (final dot in [walking, car]) {
      // Standing 8 m beside the route for a while: the resting point drifts
      // there from the start position.
      for (var i = 0; i < 40; i++) {
        final p = _at(50, 8);
        dot.onFix(
          latitude: p.latitude,
          longitude: p.longitude,
          accuracy: 5,
          reportedSpeed: 0,
          speedAccuracy: 0.5,
          now: now.add(Duration(seconds: i)),
        );
      }
      dot.tick(1 / 60, now.add(const Duration(seconds: 60)));
      expect(dot.onLine, isTrue);
    }
    expect(walking.snapped, isFalse);
    expect(_dist(walking.dot, _at(50, 8)), lessThan(2));
    expect(car.snapped, isTrue);
    expect(_dist(car.dot, _at(50)), lessThan(1));
  });

  test('GPS noise does not slide the dot back along the route', () {
    final dot = _dotAt(100);
    final start = DateTime(2026, 1, 1, 8);
    // Walk to 130 m, then a fix 6 m behind.
    for (var i = 1; i <= 30; i++) {
      final p = _at(100 + i.toDouble());
      dot.onFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracy: 5,
        reportedSpeed: 1,
        speedAccuracy: 0.5,
        now: start.add(Duration(seconds: i)),
      );
    }
    final before = dot.progress.traveledMeters;
    final back = _at(before - 6);
    dot.onFix(
      latitude: back.latitude,
      longitude: back.longitude,
      accuracy: 5,
      reportedSpeed: 1,
      speedAccuracy: 0.5,
      now: start.add(const Duration(seconds: 31)),
    );
    expect(dot.progress.traveledMeters, greaterThanOrEqualTo(before));
  });

  test('the accuracy circle eases toward the reported accuracy', () {
    final dot = _dotAt(100);
    final start = DateTime(2026, 1, 1, 8);
    final p = _at(100);
    dot.onFix(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracy: 40,
      reportedSpeed: 0,
      now: start.add(const Duration(seconds: 1)),
    );
    dot.tick(0.1, start.add(const Duration(milliseconds: 1100)));
    expect(dot.drawnAccuracy, inExclusiveRange(5, 40));
    for (var i = 0; i < 60; i++) {
      dot.tick(1 / 30, start.add(Duration(milliseconds: 1100 + i * 33)));
    }
    expect(dot.drawnAccuracy, closeTo(40, 1));
  });

  test('freeze stops the dot', () {
    final dot = _dotAt(100)..freeze();
    final before = dot.dot;
    final p = _at(150);
    dot.onFix(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracy: 5,
      reportedSpeed: 1.3,
      speedAccuracy: 0.5,
      now: DateTime(2026, 1, 1, 8, 0, 1),
    );
    dot.tick(1, DateTime(2026, 1, 1, 8, 0, 3));
    expect(dot.dot, before);
  });

  test('indoors: the phone is still and its readings wander 10 m', () {
    final dot = _dotAt(100);
    final start = DateTime(2026, 1, 1, 8);
    final random = math.Random(3);
    var path = 0.0;
    var last = dot.dot;
    // Two minutes of readings jumping between spots up to ~11 m apart,
    // each claiming ±3 m.
    for (var i = 1; i <= 120; i++) {
      final spot = (i ~/ 15).isEven ? 0.0 : 11.0;
      final p = _at(
        100 + spot + random.nextDouble() * 2,
        random.nextDouble() * 2,
      );
      dot
        ..deviceStill = true
        ..onFix(
          latitude: p.latitude,
          longitude: p.longitude,
          accuracy: 3,
          reportedSpeed: 0,
          now: start.add(Duration(seconds: i)),
        );
      for (var f = 1; f <= 30; f++) {
        dot.tick(1 / 30, start.add(Duration(milliseconds: i * 1000 + f * 33)));
        path += _dist(last, dot.dot);
        last = dot.dot;
      }
    }
    // It may settle once at the start, then holds.
    expect(path, lessThan(15));
    expect(dot.moving, isFalse);
  });
}
