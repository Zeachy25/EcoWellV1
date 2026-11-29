import 'package:ecowell/core/utils/format.dart';
import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('paceSecondsPerKm', () {
    test('turns distance and time into seconds per kilometre', () {
      expect(paceSecondsPerKm(1000, 300), 300); // 5:00 /km
      expect(paceSecondsPerKm(2000, 720), 360); // 6:00 /km
    });

    test('is null until there is real movement', () {
      expect(paceSecondsPerKm(0, 300), isNull);
      expect(paceSecondsPerKm(9, 300), isNull);
      expect(paceSecondsPerKm(1000, 0), isNull);
    });
  });

  group('newRunId', () {
    test('looks like a UUID v4 (Supabase accepts it as the primary key)',
        () {
      final pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(newRunId(), matches(pattern));
      expect(newRunId(), isNot(equals(newRunId())));
    });
  });

  group('RunPoint', () {
    test('survives the [lat, lng, epochSeconds] round trip', () {
      final original = RunPoint(
        lat: 14.5995,
        lng: 120.9842,
        time: DateTime(2026, 10, 20, 6, 30),
      );

      final restored = RunPoint.fromJson(original.toJson().cast<dynamic>());

      expect(restored.lat, original.lat);
      expect(restored.lng, original.lng);
      expect(
        restored.time.millisecondsSinceEpoch ~/ 1000,
        original.time.millisecondsSinceEpoch ~/ 1000,
      );
    });
  });

  group('RunRecord storage', () {
    final started = DateTime(2026, 10, 20, 6, 30);
    final ended = started.add(const Duration(minutes: 15));

    RunRecord record({RunStatus status = RunStatus.pendingSync}) {
      return RunRecord(
        id: '0f1e2d3c-4b5a-4697-8899-aabbccddeeff',
        userId: 'user-1',
        type: RunActivityType.run,
        startedAt: started,
        endedAt: ended,
        distanceMeters: 2000,
        durationSeconds: 720,
        path: [
          RunPoint(lat: 14.6, lng: 121.0, time: started),
          RunPoint(lat: 14.61, lng: 121.01, time: ended),
        ],
        status: status,
      );
    }

    test('computes average pace from the stored numbers', () {
      expect(record().avgPaceSecondsPerKm, 360); // 2 km in 12 min
    });

    test('round-trips through the local SQLite row shape', () {
      final row = <String, Object?>{
        'id': record().id,
        'user_id': record().userId,
        'activity_type': 'run',
        'started_at': started.toUtc().millisecondsSinceEpoch,
        'ended_at': ended.toUtc().millisecondsSinceEpoch,
        'distance_m': 2000.0,
        'duration_s': 720,
        // The store writes the path as a JSON string.
        'path': '[[14.6,121.0,${started.millisecondsSinceEpoch ~/ 1000}],'
            '[14.61,121.01,${ended.millisecondsSinceEpoch ~/ 1000}]]',
        'status': 'pendingSync',
        'updated_at': ended.millisecondsSinceEpoch,
      };

      final restored = RunRecord.fromRow(row);

      expect(restored, isNotNull);
      expect(restored!.id, record().id);
      expect(restored.type, RunActivityType.run);
      expect(restored.distanceMeters, 2000);
      expect(restored.durationSeconds, 720);
      expect(restored.avgPaceSecondsPerKm, 360);
      expect(restored.path, hasLength(2));
      expect(restored.status, RunStatus.pendingSync);
    });

    test('rejects an active checkpoint row but keeps finished ones', () {
      final activeRow = <String, Object?>{
        'id': record().id,
        'user_id': record().userId,
        'activity_type': 'walk',
        'started_at': started.toUtc().millisecondsSinceEpoch,
        'ended_at': ended.toUtc().millisecondsSinceEpoch,
        'distance_m': 100.0,
        'duration_s': 60,
        'path': '[]',
        'status': 'active',
        'updated_at': ended.millisecondsSinceEpoch,
      };

      final restored = RunRecord.fromRow(activeRow);
      expect(restored!.status, RunStatus.active);
      expect(restored.path, isEmpty);

      final badRow = {...activeRow, 'activity_type': 'cycling'};
      expect(RunRecord.fromRow(badRow), isNull);
    });

    test('toInsertJson sends the client id, pace and polyline', () {
      final json = record().toInsertJson();

      expect(json['id'], record().id);
      expect(json['user_id'], 'user-1');
      expect(json['activity_type'], 'run');
      expect(json['duration_s'], 720);
      expect(json['avg_pace_s_per_km'], 360);
      expect(json['path'], isA<List<dynamic>>());
      expect((json['path'] as List).first, hasLength(3));
    });
  });

  group('save screen details', () {
    final started = DateTime(2026, 11, 29, 15, 7);
    final base = RunRecord(
      id: '0f1e2d3c-4b5a-4697-8899-aabbccddeeff',
      userId: 'user-1',
      type: RunActivityType.walk,
      startedAt: started,
      endedAt: started.add(const Duration(minutes: 20)),
      distanceMeters: 1500,
      durationSeconds: 1200,
      path: const [],
    );

    test('suggests a title from the time of day and the activity', () {
      expect(
        defaultRunTitle(DateTime(2026, 1, 1, 6), RunActivityType.run),
        'Morning Run',
      );
      expect(defaultRunTitle(started, RunActivityType.walk), 'Afternoon Walk');
      expect(
        defaultRunTitle(DateTime(2026, 1, 1, 19), RunActivityType.walk),
        'Evening Walk',
      );
      expect(
        defaultRunTitle(DateTime(2026, 1, 1, 2), RunActivityType.run),
        'Night Run',
      );
      expect(base.displayTitle, 'Afternoon Walk');
    });

    test('withDetails trims text, drops blanks and bad feelings', () {
      final r = base.withDetails(
        title: '  Park loop ',
        description: '   ',
        feeling: 9,
        privateNotes: 'knee ok',
      );
      expect(r.title, 'Park loop');
      expect(r.description, isNull);
      expect(r.feeling, isNull);
      expect(r.privateNotes, 'knee ok');
      expect(r.displayTitle, 'Park loop');

      expect(
        base
            .withDetails(
              title: null,
              description: null,
              feeling: 5,
              privateNotes: null,
            )
            .feeling,
        5,
      );
    });

    test('copyWith keeps the details and can change the type', () {
      final r = base
          .withDetails(
            title: 'Loop',
            description: 'Nice',
            feeling: 4,
            privateNotes: null,
          )
          .copyWith(type: RunActivityType.run, status: RunStatus.synced);
      expect(r.type, RunActivityType.run);
      expect(r.title, 'Loop');
      expect(r.feeling, 4);
      expect(r.status, RunStatus.synced);
    });

    test('toInsertJson sends the details, or leaves them out', () {
      final r = base.withDetails(
        title: 'Loop',
        description: 'Nice',
        feeling: 4,
        privateNotes: 'secret',
      );
      final full = r.toInsertJson();
      expect(full['title'], 'Loop');
      expect(full['feeling'], 4);
      expect(full['private_notes'], 'secret');

      final legacy = r.toInsertJson(includeDetails: false);
      expect(legacy.containsKey('title'), isFalse);
      expect(legacy.containsKey('private_notes'), isFalse);
      expect(legacy['distance_m'], 1500);
    });

    test('fromRow reads the detail columns and ignores bad feelings', () {
      final row = <String, Object?>{
        'id': base.id,
        'user_id': 'user-1',
        'activity_type': 'walk',
        'started_at': started.toUtc().millisecondsSinceEpoch,
        'ended_at': started.toUtc().millisecondsSinceEpoch,
        'distance_m': 1500.0,
        'duration_s': 1200,
        'path': '[]',
        'status': 'pendingSync',
        'title': 'Loop',
        'description': '',
        'feeling': 3,
        'private_notes': null,
      };
      final r = RunRecord.fromRow(row)!;
      expect(r.title, 'Loop');
      expect(r.description, isNull);
      expect(r.feeling, 3);

      expect(RunRecord.fromRow({...row, 'feeling': 0})!.feeling, isNull);
      // Rows written before the save screen have none of these columns.
      final old = Map<String, Object?>.of(row)
        ..remove('title')
        ..remove('feeling');
      expect(RunRecord.fromRow(old)!.title, isNull);
    });
  });

  group('recentPaceSecondsPerKm', () {
    final t0 = DateTime(2026, 11, 29, 6);

    // Points heading north; 0.0001 deg latitude is about 11.1 m.
    List<RunPoint> walk(int count, {int secondsApart = 5}) => [
      for (var i = 0; i < count; i++)
        RunPoint(
          lat: 14.6 + i * 0.0001,
          lng: 121.0,
          time: t0.add(Duration(seconds: i * secondsApart)),
        ),
    ];

    test('measures the pace of the last stretch', () {
      // 11.1 m every 5 s = about 450 s/km (7:30 /km).
      final path = walk(12);
      final pace = recentPaceSecondsPerKm(path, path.last.time);
      expect(pace, isNotNull);
      expect(pace!, inInclusiveRange(440, 460));
    });

    test('is null when stopped or with too little data', () {
      final path = walk(12);
      final later = path.last.time.add(const Duration(seconds: 30));
      expect(recentPaceSecondsPerKm(path, later), isNull);
      expect(recentPaceSecondsPerKm(walk(1), t0), isNull);
      final short = walk(2, secondsApart: 3);
      expect(recentPaceSecondsPerKm(short, short.last.time), isNull);
    });

    test('metersBetween matches a known distance', () {
      expect(metersBetween(14.6, 121.0, 14.6001, 121.0), closeTo(11.1, 0.2));
    });
  });

  group('RunState', () {
    test('is only tracking while recording or paused', () {
      const idle = RunState();
      expect(idle.isTracking, isFalse);

      const recording =
          RunState(phase: RunPhase.recording, distanceMeters: 100);
      expect(recording.isTracking, isTrue);
      expect(recording.avgPaceSecondsPerKm, isNull);

      const finished = RunState(phase: RunPhase.finished);
      expect(finished.isTracking, isFalse);
    });
  });

  group('run formatters', () {
    test('formatPace renders minutes and seconds', () {
      expect(formatPace(342), '5:42');
      expect(formatPace(65), '1:05');
      expect(formatPace(null), '-');
    });

    test('formatKm shows kilometres with two decimals', () {
      expect(formatKm(0), '0.00');
      expect(formatKm(690), '0.69');
      expect(formatKm(12346), '12.35');
    });

    test('formatTimer grows into hours', () {
      expect(formatTimer(65), '01:05');
      expect(formatTimer(3661), '1:01:01');
    });
  });
}
