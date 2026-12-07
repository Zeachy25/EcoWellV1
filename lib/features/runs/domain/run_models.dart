import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/uuid.dart';

/// What the user is recording: a walk or a run.
enum RunActivityType {
  walk,
  run;

  String get label => this == RunActivityType.run ? 'Run' : 'Walk';

  IconData get icon => this == RunActivityType.run
      ? Icons.directions_run
      : Icons.directions_walk;

  String get wire => name;
}

/// Where the recorder is in its life cycle.
enum RunPhase {
  /// Nothing recorded yet.
  idle,

  /// GPS is being tracked and the timer is running.
  recording,

  /// Paused: the timer and the path are frozen.
  paused,

  /// Stopped; the finished run is waiting to be saved or discarded.
  finished,
}

/// Whether a saved run has reached the server yet.
enum RunStatus {
  /// Still being recorded (checkpoint only, never shown in history).
  active,

  /// Finished on the phone, waiting for the network.
  pendingSync,

  /// The server has it; the local row is kept as the offline history.
  synced,
}

/// One recorded GPS sample.
class RunPoint {
  const RunPoint({required this.lat, required this.lng, required this.time});

  final double lat;
  final double lng;
  final DateTime time;

  LatLng get latLng => LatLng(lat, lng);

  /// Stored and uploaded as `[lat, lng, epochSeconds]`.
  List<num> toJson() => [
    lat,
    lng,
    time.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond,
  ];

  static RunPoint fromJson(List<dynamic> raw) {
    return RunPoint(
      lat: (raw[0] as num).toDouble(),
      lng: (raw[1] as num).toDouble(),
      time: DateTime.fromMillisecondsSinceEpoch(
        (raw[2] as num).toInt() * Duration.millisecondsPerSecond,
        isUtc: true,
      ).toLocal(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RunPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

/// Average pace in seconds per kilometre, or null when there is not
/// enough movement to say anything useful.
int? paceSecondsPerKm(double distanceMeters, int durationSeconds) {
  if (distanceMeters < 10 || durationSeconds <= 0) return null;
  return (durationSeconds / (distanceMeters / 1000)).round();
}

/// Average pace over the time spent moving, so standing still (at a
/// crossing, on a bench) does not make the pace slower. Falls back to the
/// total time when there is no moving time (runs saved before it existed).
int? movingPaceSecondsPerKm(
  double distanceMeters, {
  required int? movingSeconds,
  required int totalSeconds,
}) {
  final seconds = movingSeconds != null && movingSeconds > 0
      ? movingSeconds
      : totalSeconds;
  return paceSecondsPerKm(distanceMeters, seconds);
}

/// Straight-line metres between two GPS points (haversine). Pure Dart so
/// the domain layer stays testable without the geolocator plugin.
double metersBetween(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// The pace of the last [window] of the run (seconds per kilometre), shown
/// big in the middle of the live stats like Strava's split pace. Null when
/// the user has stopped (no new point for [staleAfter]) or the window holds
/// too little movement to be meaningful.
int? recentPaceSecondsPerKm(
  List<RunPoint> path,
  DateTime now, {
  Duration window = const Duration(seconds: 45),
  Duration staleAfter = const Duration(seconds: 15),
}) {
  if (path.length < 2) return null;
  final last = path.last;
  if (now.difference(last.time) > staleAfter) return null;

  final from = last.time.subtract(window);
  var start = path.length - 1;
  while (start > 0 && !path[start - 1].time.isBefore(from)) {
    start--;
  }
  // Include one point before the window so the first segment counts, but
  // not one from before a pause (that gap would drag the pace down).
  if (start > 0 && !path[start - 1].time.isBefore(from.subtract(staleAfter))) {
    start--;
  }

  var meters = 0.0;
  for (var i = start + 1; i < path.length; i++) {
    final a = path[i - 1];
    final b = path[i];
    meters += metersBetween(a.lat, a.lng, b.lat, b.lng);
  }
  final seconds = last.time.difference(path[start].time).inSeconds;
  if (meters < 15 || seconds < 10) return null;
  return (seconds / (meters / 1000)).round();
}

/// "Morning Walk", "Afternoon Run", ... the suggested title on the save
/// screen, based on when the activity started.
String defaultRunTitle(DateTime startedAt, RunActivityType type) {
  final h = startedAt.hour;
  final part = h >= 5 && h < 12
      ? 'Morning'
      : h >= 12 && h < 18
      ? 'Afternoon'
      : h >= 18 && h < 22
      ? 'Evening'
      : 'Night';
  return '$part ${type.label}';
}

/// "How did that feel?" on the save screen: 1 (drained) to 5 (refreshed).
/// Stored as `feeling` so it can sit next to the PSS-4 stress data later.
const runFeelingEmojis = [
  '\u{1F62B}', // tired face
  '\u{1F615}', // confused
  '\u{1F610}', // neutral
  '\u{1F642}', // slight smile
  '\u{1F33F}', // herb: refreshed, the EcoWell way
];
const runFeelingLabels = ['Drained', 'Tired', 'Okay', 'Good', 'Refreshed'];

/// [feeling] when it is 1-5, otherwise null (so it can index the lists).
int? _validFeeling(int? feeling) =>
    feeling != null && feeling >= 1 && feeling <= 5 ? feeling : null;

/// Trims [text] and turns an empty result into null.
String? _clean(String? text) {
  final t = text?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// A fresh client-side id for a run: a proper UUID v4, so Supabase
/// accepts it as the primary key. The same id is written on the phone and
/// sent with the insert, so retrying a failed upload never creates a
/// duplicate row.
String newRunId() => newUuidV4();

/// Live state of an active Quick Run. The recorder publishes a fresh copy
/// whenever anything changes; the record screen renders it as it comes.
class RunState {
  const RunState({
    this.phase = RunPhase.idle,
    this.type = RunActivityType.walk,
    this.startedAt,
    this.elapsedSeconds = 0,
    this.movingSeconds = 0,
    this.distanceMeters = 0,
    this.path = const [],
    this.lastPosition,
  });

  final RunPhase phase;
  final RunActivityType type;

  /// Original start time (before any pause, resume or app restart).
  final DateTime? startedAt;

  /// Timer seconds, excluding paused time.
  final int elapsedSeconds;

  /// Portion of [elapsedSeconds] spent actually moving.
  final int movingSeconds;

  final double distanceMeters;
  final List<RunPoint> path;

  /// Smoothed position from the latest usable fix (every fix, also while
  /// standing or paused), for the camera. The recorded [path] uses the
  /// raw fixes.
  final LatLng? lastPosition;

  bool get isTracking =>
      phase == RunPhase.recording || phase == RunPhase.paused;

  /// Distance over moving time: it stays put while the user stands still.
  int? get avgPaceSecondsPerKm => movingPaceSecondsPerKm(
    distanceMeters,
    movingSeconds: movingSeconds,
    totalSeconds: elapsedSeconds,
  );
}

/// A finished (or checkpointed) run as stored on the phone and uploaded
/// to Supabase.
class RunRecord {
  const RunRecord({
    required this.id,
    required this.userId,
    required this.type,
    required this.startedAt,
    required this.endedAt,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.path,
    this.movingSeconds,
    this.status = RunStatus.pendingSync,
    this.title,
    this.description,
    this.feeling,
    this.privateNotes,
  });

  final String id;
  final String userId;
  final RunActivityType type;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceMeters;

  /// Active timer seconds (excludes pauses).
  final int durationSeconds;

  /// Part of [durationSeconds] spent moving. Null for runs saved before
  /// moving time was recorded.
  final int? movingSeconds;

  final List<RunPoint> path;
  final RunStatus status;

  /// Name given on the save screen ("Afternoon Walk" by default).
  final String? title;

  /// "How'd it go?" text from the save screen.
  final String? description;

  /// 1-5, see [runFeelingLabels]. Null when the user skipped it.
  final int? feeling;

  /// Notes only the owner can see.
  final String? privateNotes;

  /// Distance over moving time (total time for older runs).
  int? get avgPaceSecondsPerKm => movingPaceSecondsPerKm(
    distanceMeters,
    movingSeconds: movingSeconds,
    totalSeconds: durationSeconds,
  );

  /// Moving time when it differs from the total time (the user stood still
  /// for a while), so screens only show it when it adds something. Null
  /// for runs saved before moving time was recorded.
  int? get shownMovingSeconds {
    final moving = movingSeconds;
    if (moving == null || moving <= 0 || moving >= durationSeconds) {
      return null;
    }
    return moving;
  }

  /// The saved title, or the suggested one for older runs without a title.
  String get displayTitle => title ?? defaultRunTitle(startedAt, type);

  RunRecord copyWith({
    String? userId,
    RunActivityType? type,
    double? distanceMeters,
    int? durationSeconds,
    int? movingSeconds,
    List<RunPoint>? path,
    RunStatus? status,
  }) {
    return RunRecord(
      id: id,
      userId: userId ?? this.userId,
      type: type ?? this.type,
      startedAt: startedAt,
      endedAt: endedAt,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      movingSeconds: movingSeconds ?? this.movingSeconds,
      path: path ?? this.path,
      status: status ?? this.status,
      title: title,
      description: description,
      feeling: feeling,
      privateNotes: privateNotes,
    );
  }

  /// The same run with the details from the save screen. Blank text is
  /// stored as null; [feeling] outside 1-5 is dropped.
  RunRecord withDetails({
    required String? title,
    required String? description,
    required int? feeling,
    required String? privateNotes,
  }) {
    return RunRecord(
      id: id,
      userId: userId,
      type: type,
      startedAt: startedAt,
      endedAt: endedAt,
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      movingSeconds: movingSeconds,
      path: path,
      status: status,
      title: _clean(title),
      description: _clean(description),
      feeling: _validFeeling(feeling),
      privateNotes: _clean(privateNotes),
    );
  }

  /// The payload sent to Supabase (the `runs` table). The client-generated
  /// [id] is included so a retried upload is idempotent. With
  /// [includeDetails] or [includeMoving] false those columns are left out,
  /// for a server where `supabase/runs.sql` has not been re-run yet.
  Map<String, Object?> toInsertJson({
    bool includeDetails = true,
    bool includeMoving = true,
  }) => {
    'id': id,
    'user_id': userId,
    'activity_type': type.wire,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt.toUtc().toIso8601String(),
    'distance_m': distanceMeters,
    'duration_s': durationSeconds,
    'avg_pace_s_per_km': avgPaceSecondsPerKm,
    'path': [for (final p in path) p.toJson()],
    if (includeMoving) 'moving_s': movingSeconds,
    if (includeDetails) ...{
      'title': title,
      'description': description,
      'feeling': feeling,
      'private_notes': privateNotes,
    },
  };

  /// Reads a row written by `RunStore` (local SQLite). Accepts the path
  /// either as a JSON string or as an already-decoded list.
  static RunRecord? fromRow(Map<String, Object?> row) {
    final type = RunActivityType.values.asNameMap()[row['activity_type']];
    final started = row['started_at'];
    final ended = row['ended_at'];
    if (type == null || started is! int || ended is! int) return null;

    Object? rawPath = row['path'];
    if (rawPath is String) {
      rawPath = rawPath.isEmpty
          ? const <dynamic>[]
          : jsonDecode(rawPath) as dynamic;
    }
    final points = <RunPoint>[];
    if (rawPath is List) {
      for (final item in rawPath) {
        if (item is List && item.length >= 3) {
          points.add(RunPoint.fromJson(item));
        }
      }
    }

    return RunRecord(
      id: row['id'] as String,
      userId: row['user_id'] as String? ?? '',
      type: type,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        started,
        isUtc: true,
      ).toLocal(),
      endedAt: DateTime.fromMillisecondsSinceEpoch(
        ended,
        isUtc: true,
      ).toLocal(),
      distanceMeters: (row['distance_m'] as num?)?.toDouble() ?? 0,
      durationSeconds: (row['duration_s'] as num?)?.toInt() ?? 0,
      movingSeconds: (row['moving_s'] as num?)?.toInt(),
      path: points,
      status:
          RunStatus.values.asNameMap()[row['status'] as String?] ??
          RunStatus.pendingSync,
      title: _clean(row['title'] as String?),
      description: _clean(row['description'] as String?),
      feeling: _validFeeling((row['feeling'] as num?)?.toInt()),
      privateNotes: _clean(row['private_notes'] as String?),
    );
  }
}
