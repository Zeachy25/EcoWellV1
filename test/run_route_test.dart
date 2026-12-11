import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:ecowell/features/runs/domain/run_route.dart';
import 'package:flutter_test/flutter_test.dart';

/// A straight run north: [count] points 100 m apart, one every 30 s.
RunRecord _straightRun({
  required int count,
  required int durationSeconds,
  double? distanceMeters,
}) {
  final start = DateTime(2026, 11, 30, 15);
  const metersPerDegree = 111194.93; // haversine radius used by the app
  final path = [
    for (var i = 0; i < count; i++)
      RunPoint(
        lat: 6.95 + i * 100 / metersPerDegree,
        lng: 126.21,
        time: start.add(Duration(seconds: 30 * i)),
      ),
  ];
  return RunRecord(
    id: 'r',
    userId: 'u',
    type: RunActivityType.run,
    startedAt: start,
    endedAt: start.add(Duration(seconds: durationSeconds)),
    distanceMeters: distanceMeters ?? (count - 1) * 100,
    durationSeconds: durationSeconds,
    path: path,
  );
}

void main() {
  test('no timeline without at least two points', () {
    expect(RunTimeline.of(_straightRun(count: 1, durationSeconds: 60)), isNull);
  });

  test('totals end exactly on the saved distance and time', () {
    // GPS clock says 30 min, but the timer (pauses left out) says 25.
    final t = RunTimeline.of(
      _straightRun(count: 61, durationSeconds: 1500, distanceMeters: 6020),
    )!;
    expect(t.totalMeters, closeTo(6020, 0.01));
    expect(t.totalSeconds, closeTo(1500, 0.01));
  });

  test('position halfway along', () {
    final t = RunTimeline.of(_straightRun(count: 11, durationSeconds: 300))!;
    final p = t.at(0.5);
    expect(p.meters, closeTo(500, 0.5));
    expect(p.seconds, closeTo(150, 0.5));
    expect(t.pathTo(p).length, p.index + 1);
    expect(t.at(1).point.latitude, closeTo(t.points.last.latitude, 1e-9));
  });

  test('splits: whole kilometres plus the part left over', () {
    // 3.2 km in 32 x 100 m, 30 s each -> 5:00 per km.
    final t = RunTimeline.of(_straightRun(count: 33, durationSeconds: 960))!;
    final splits = t.splits();
    expect(splits.length, 4);
    expect(splits.take(3).every((s) => s.isWholeKm), isTrue);
    expect(splits.map((s) => s.number), [1, 2, 3, 4]);
    for (final s in splits) {
      expect(s.paceSecondsPerKm, closeTo(300, 2));
    }
    expect(splits.last.km, closeTo(0.2, 0.001));
    final total = splits.fold<double>(0, (sum, s) => sum + s.seconds);
    expect(total, closeTo(960, 0.5));
  });

  test('a stop does not slow down every split', () {
    // 2 km at 5:00 /km, with a 10-minute stop (no new point) after 1.5 km.
    const metersPerDegree = 111194.93;
    final start = DateTime(2026, 11, 30, 15);
    var seconds = 0;
    final path = <RunPoint>[];
    for (var i = 0; i <= 40; i++) {
      if (i == 31) seconds += 600; // stood still, then walked on
      path.add(
        RunPoint(
          lat: 6.95 + i * 50 / metersPerDegree,
          lng: 126.21,
          time: start.add(Duration(seconds: seconds)),
        ),
      );
      seconds += 15; // 50 m every 15 s = 5:00 /km
    }
    final run = RunRecord(
      id: 'r',
      userId: 'u',
      type: RunActivityType.run,
      startedAt: start,
      endedAt: start.add(Duration(seconds: seconds)),
      distanceMeters: 2000,
      durationSeconds: 600 + 600,
      movingSeconds: 600,
      path: path,
    );
    final splits = RunTimeline.of(run)!.splits();
    expect(splits, hasLength(2));
    for (final split in splits) {
      expect(split.paceSecondsPerKm, closeTo(300, 2));
    }
  });

  test('a long gap with real movement still counts', () {
    expect(RunTimeline.isStop(100, const Duration(seconds: 30)), isFalse);
    expect(RunTimeline.isStop(6, const Duration(seconds: 60)), isTrue);
    expect(RunTimeline.isStop(0, const Duration(seconds: 10)), isFalse);
  });

  test('a leftover under 50 m is not a split', () {
    // 2.02 km: two splits only.
    final t = RunTimeline.of(
      _straightRun(count: 21, durationSeconds: 600, distanceMeters: 2020),
    )!;
    expect(t.splits().length, 2);
  });
}
