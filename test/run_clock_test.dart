import 'package:ecowell/features/runs/domain/run_clock.dart';
import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 1, 6);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('RunClock', () {
    test('counts real time even when ticks are skipped', () {
      // The screen was off and the 1-second ticks came 30 s apart.
      final clock = RunClock()..start(at(0));
      clock.advance(at(30), movingUntil: at(60));
      clock.advance(at(60), movingUntil: at(60));
      expect(clock.elapsedSeconds, 60);
      expect(clock.movingSeconds, 60);
    });

    test('standing still adds elapsed time but no moving time', () {
      final clock = RunClock()..start(at(0));
      // Moving for the first 20 s, then standing still until 120 s.
      clock.advance(at(10), movingUntil: at(20));
      clock.advance(at(60), movingUntil: at(20));
      clock.advance(at(120), movingUntil: at(20));
      expect(clock.elapsedSeconds, 120);
      expect(clock.movingSeconds, 20);
    });

    test('paused time is not counted', () {
      final clock = RunClock()..start(at(0));
      clock.stop(at(60), movingUntil: at(60));
      clock.advance(at(300), movingUntil: at(300)); // paused: ignored
      clock
        ..start(at(300))
        ..advance(at(330), movingUntil: at(330));
      expect(clock.elapsedSeconds, 90);
      expect(clock.movingSeconds, 90);
    });

    test('continues from saved totals after an app restart', () {
      final clock = RunClock(elapsedMs: 600000, movingMs: 500000)
        ..start(at(0))
        ..advance(at(10), movingUntil: at(10));
      expect(clock.elapsedSeconds, 610);
      expect(clock.movingSeconds, 510);
    });

    test('a phone clock that goes back adds nothing', () {
      final clock = RunClock()..start(at(100));
      clock.advance(at(50), movingUntil: at(200));
      expect(clock.elapsedSeconds, 0);
      clock.advance(at(60), movingUntil: at(200));
      expect(clock.elapsedSeconds, 10);
    });
  });

  group('average pace', () {
    test('uses moving time, so standing still does not slow it', () {
      // 1 km in 5 min of moving, plus 5 min standing at a crossing.
      expect(
        movingPaceSecondsPerKm(1000, movingSeconds: 300, totalSeconds: 600),
        300,
      );
    });

    test('older runs without moving time use the total time', () {
      expect(
        movingPaceSecondsPerKm(1000, movingSeconds: null, totalSeconds: 600),
        600,
      );
      expect(
        movingPaceSecondsPerKm(1000, movingSeconds: 0, totalSeconds: 600),
        600,
      );
    });

    test('the live average stays put while the user stands still', () {
      const moving = RunState(
        elapsedSeconds: 300,
        movingSeconds: 300,
        distanceMeters: 1000,
      );
      const standing = RunState(
        elapsedSeconds: 420,
        movingSeconds: 300,
        distanceMeters: 1000,
      );
      expect(standing.avgPaceSecondsPerKm, moving.avgPaceSecondsPerKm);
    });

    test('a saved run shows moving time only when it differs', () {
      RunRecord run(int? moving) => RunRecord(
        id: 'r',
        userId: 'u',
        type: RunActivityType.walk,
        startedAt: t0,
        endedAt: at(600),
        distanceMeters: 1000,
        durationSeconds: 600,
        movingSeconds: moving,
        path: const [],
      );
      expect(run(450).shownMovingSeconds, 450);
      expect(run(450).avgPaceSecondsPerKm, 450);
      expect(run(600).shownMovingSeconds, isNull);
      expect(run(null).shownMovingSeconds, isNull);
      expect(run(450).toInsertJson()['moving_s'], 450);
      expect(
        run(450).toInsertJson(includeMoving: false).containsKey('moving_s'),
        isFalse,
      );
    });
  });
}
