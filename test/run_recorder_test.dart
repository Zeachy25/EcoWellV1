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
      expect(r.state.value.distanceMeters, closeTo(17, 0.5));
      expect(r.state.value.path, hasLength(4));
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
