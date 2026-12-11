import 'dart:math' as math;

import 'package:ecowell/features/runs/data/run_recorder.dart';
import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

const _metersPerDegree = 111194.93;

/// A fix [meters] north of the start, [seconds] into the run.
Position _fix(double meters, int seconds) => Position(
  latitude: 14.6 + meters / _metersPerDegree,
  longitude: 121.0,
  timestamp: DateTime(2026, 12, 1, 6).add(Duration(seconds: seconds)),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 1.5,
  speedAccuracy: 0,
);

/// A fix [north]/[east] metres from the start, with its own accuracy and
/// the speed the phone reports.
Position _at(
  double north,
  double east,
  int seconds, {
  double accuracy = 15,
  double speed = 0,
}) => Position(
  latitude: 14.6 + north / _metersPerDegree,
  longitude: 121.0 + east / (_metersPerDegree * 0.968), // cos(14.6°)
  timestamp: DateTime(2026, 12, 1, 6).add(Duration(seconds: seconds)),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

/// GPS-like wander of up to +-[size] m, the same every run.
double Function() _wander(int seed, double size) {
  final r = math.Random(seed);
  return () => (r.nextDouble() * 2 - 1) * size;
}

RunRecorder _recorder() =>
    RunRecorder(onCheckpoint: (_) async {}, onDiscarded: (_) async {});

void main() {
  group('segments', () {
    test('walking adds the distance between fixes', () {
      final r = _recorder()..beginForTest(RunActivityType.walk);
      addTearDown(r.dispose);
      r
        ..handlePositionForTest(_fix(0, 0))
        ..handlePositionForTest(_fix(7, 5))
        ..handlePositionForTest(_fix(14, 10));
      expect(r.state.value.distanceMeters, closeTo(14, 0.5));
    });

    test('distance covered while paused is not counted', () {
      final r = _recorder()..beginForTest(RunActivityType.walk);
      addTearDown(r.dispose);
      r
        ..handlePositionForTest(_fix(0, 0))
        ..handlePositionForTest(_fix(10, 5))
        ..pause()
        ..resumePaused()
        // 300 m further on after a 5-minute pause: a plausible speed, but
        // none of it was recorded.
        ..handlePositionForTest(_fix(310, 305))
        ..handlePositionForTest(_fix(317, 310));
      // 10 m before and 7 m after the pause, a little less after smoothing;
      // the 300 m during the pause must not count.
      expect(r.state.value.distanceMeters, closeTo(17, 4));
      expect(r.state.value.path, hasLength(4));
    });
  });

  group('GPS drift', () {
    test('standing still with a wandering 15 m fix adds no distance', () {
      for (var seed = 1; seed <= 10; seed++) {
        final r = _recorder()..beginForTest(RunActivityType.walk);
        addTearDown(r.dispose);
        final w = _wander(seed, 10);
        // Two minutes, one fix a second; the phone reports a little speed.
        for (var s = 0; s < 120; s++) {
          r.handlePositionForTest(_at(w(), w(), s, speed: 0.3));
        }
        expect(r.state.value.distanceMeters, lessThan(1), reason: 'seed $seed');
      }
    });

    test('walking is recorded on a phone that always reports speed 0', () {
      final r = _recorder()..beginForTest(RunActivityType.walk);
      addTearDown(r.dispose);
      final w = _wander(4, 4);
      for (var s = 0; s <= 120; s++) {
        r.handlePositionForTest(_at(1.4 * s + w(), w(), s, accuracy: 8));
      }
      // 168 m walked; the first metres go by before the filter is sure.
      expect(r.state.value.distanceMeters, closeTo(168, 20));
    });

    test('the camera position moves on every fix, even without a point', () {
      final r = _recorder()..beginForTest(RunActivityType.walk);
      addTearDown(r.dispose);
      r.handlePositionForTest(_at(0, 0, 0, accuracy: 5));
      final first = r.state.value.lastPosition;
      r.handlePositionForTest(_at(2, 0, 1, accuracy: 5)); // too small a step
      expect(r.state.value.path, hasLength(1));
      expect(r.state.value.lastPosition, isNot(first));
    });

    test('a step must beat the GPS error', () {
      expect(RunRecorder.minStepFor(3), 5);
      expect(RunRecorder.minStepFor(20), 20);
    });

    test('moving needs the filter to agree with the phone', () {
      expect(
        RunRecorder.isMoving(filteredSpeed: 1.2, reportedSpeed: 0),
        isTrue,
      );
      expect(
        RunRecorder.isMoving(filteredSpeed: 0.5, reportedSpeed: 1.4),
        isTrue,
      );
      // The phone says 1.4 m/s, but the fixes are not going anywhere.
      expect(
        RunRecorder.isMoving(filteredSpeed: 0.1, reportedSpeed: 1.4),
        isFalse,
      );
      expect(
        RunRecorder.isMoving(filteredSpeed: 0.5, reportedSpeed: 0.3),
        isFalse,
      );
    });
  });

  group('RunRecorder.isPlausibleStep', () {
    test('accepts walking and running speeds', () {
      // 1.4 m/s walk and 5 m/s run, 5 seconds between fixes.
      expect(
        RunRecorder.isPlausibleStep(7, const Duration(seconds: 5)),
        isTrue,
      );
      expect(
        RunRecorder.isPlausibleStep(25, const Duration(seconds: 5)),
        isTrue,
      );
    });

    test('accepts exactly the maximum speed', () {
      expect(
        RunRecorder.isPlausibleStep(60, const Duration(seconds: 5)),
        isTrue,
      );
    });

    test('ignores a GPS jump', () {
      // 300 m in 5 s = 60 m/s.
      expect(
        RunRecorder.isPlausibleStep(300, const Duration(seconds: 5)),
        isFalse,
      );
      expect(
        RunRecorder.isPlausibleStep(61, const Duration(seconds: 5)),
        isFalse,
      );
    });

    test('a long gap (pause, app restart) makes a far point plausible', () {
      expect(
        RunRecorder.isPlausibleStep(400, const Duration(minutes: 2)),
        isTrue,
      );
    });

    test('a fix at the same time or earlier is never plausible', () {
      expect(RunRecorder.isPlausibleStep(10, Duration.zero), isFalse);
      expect(
        RunRecorder.isPlausibleStep(10, const Duration(seconds: -3)),
        isFalse,
      );
    });
  });
}
