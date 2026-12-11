import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_hub.dart';
import '../../../core/services/location_service.dart';
import '../../../core/utils/motion.dart';
import '../../../core/utils/position_filter.dart';
import '../../geofence/data/geofence_providers.dart';
import '../domain/run_clock.dart';
import '../domain/run_models.dart';
import 'run_repository.dart';

/// Records a Quick Run: listens to GPS fixes, keeps the polyline, the
/// distance and the timers, and checkpoints the run to SQLite while it is
/// going so nothing is lost if the phone kills the app.
///
/// GPS fixes come from a [LocationLease] on the shared [LocationHub]; its
/// foreground notification keeps them flowing with the screen off.
class RunRecorder {
  RunRecorder({
    required Future<void> Function(RunRecord record) onCheckpoint,
    required Future<void> Function(String id) onDiscarded,
    void Function(bool tracking)? onTrackingChanged,
    LocationHub? hub,
  }) : _onCheckpoint = onCheckpoint,
       _onDiscarded = onDiscarded,
       _onTrackingChanged = onTrackingChanged,
       _hub = hub ?? LocationHub.instance;

  final LocationHub _hub;
  final Future<void> Function(RunRecord record) _onCheckpoint;
  final Future<void> Function(String id) _onDiscarded;

  /// Called with true just before GPS tracking starts and false when it
  /// stops, so the geofence stays in precise mode during the run.
  final void Function(bool tracking)? _onTrackingChanged;
  bool _tracking = false;

  /// Ignore GPS readings worse than this (metres).
  static const maxAccuracy = 30.0;

  /// Ignore movement smaller than this between fixes (metres) so GPS jitter
  /// does not invent distance while the user stands still.
  static const minPointDistance = 5.0;

  /// The smallest step that counts for a fix of [accuracy] metres: at least
  /// [minPointDistance], and the GPS error itself. Standing still, even the
  /// smoothed position wanders around one spot and rarely gets that far
  /// from the last point; walking always does. Nothing is lost by waiting:
  /// the next point measures from the last one.
  static double minStepFor(double accuracy) =>
      math.max(minPointDistance, accuracy);

  /// True when the user is really moving (see `isMovingNow`, shared with
  /// directions).
  static bool isMoving({
    required double filteredSpeed,
    required double reportedSpeed,
  }) => isMovingNow(filteredSpeed: filteredSpeed, reportedSpeed: reportedSpeed);

  /// A fix counts as "moving" for this long after it showed movement.
  static const movingGrace = Duration(seconds: 12);

  /// Fastest believable speed for a walk or run (12 m/s = 43 km/h, above a
  /// sprinter). A fix that would need more is a GPS jump and is ignored.
  static const maxSpeedMps = 12.0;

  /// True when going [meters] in [elapsed] is possible on foot. A fix at
  /// the same time as (or before) the previous one is never plausible.
  static bool isPlausibleStep(double meters, Duration elapsed) {
    final seconds = elapsed.inMilliseconds / 1000;
    if (seconds <= 0) return false;
    return meters / seconds <= maxSpeedMps;
  }

  final ValueNotifier<RunState> state = ValueNotifier<RunState>(
    const RunState(),
  );

  LocationLease? _lease;
  Timer? _ticker;

  /// Smooths the fixes: the camera follows its position, and its speed
  /// tells real movement from GPS drift.
  final _filter = PositionFilter();

  /// A fix every second while recording. Its notification replaces the
  /// geofence's for as long as the run lasts.
  static const _demand = LocationDemand(
    accuracy: LocationAccuracy.best,
    interval: Duration(seconds: 1),
    notification: ForegroundNotificationConfig(
      notificationTitle: 'Quick Run in progress',
      notificationText:
          'Recording your walk or run. Keep EcoWell '
          'open or minimize it — the run keeps going.',
      enableWakeLock: true,
    ),
  );
  Timer? _checkpointTimer;

  final List<RunPoint> _points = [];
  DateTime? _lastMovementAt;

  /// Elapsed and moving time, counted from the wall clock.
  RunClock _clock = RunClock();

  /// Set after a pause or an app restart: the next fix starts a new
  /// segment. Where the user went in the meantime is unknown, so the jump
  /// to it adds no distance (it used to add distance without any time,
  /// which made the pace look faster).
  bool _breakSegment = false;

  /// The user counts as moving until this moment.
  DateTime? get _movingUntil => _lastMovementAt?.add(movingGrace);

  /// Points to the checkpoint row so `finish` / `discard` can update it.
  String? _activeId;

  // ---- lifecycle ---------------------------------------------------------

  /// Starts recording. Returns false when location is off or not allowed.
  Future<bool> start(RunActivityType type) async {
    if (state.value.phase == RunPhase.recording) return true;
    if (!await LocationService.ensurePermission()) return false;

    _reset();
    _activeId = newRunId();
    state.value = RunState(
      phase: RunPhase.recording,
      type: type,
      startedAt: DateTime.now(),
    );
    _listen();
    await _checkpointNow();
    return true;
  }

  /// Continues a run that was checkpointed before the app was closed.
  Future<bool> resume(RunRecord record) async {
    if (state.value.isTracking) return false;
    if (!await LocationService.ensurePermission()) return false;

    _reset();
    _activeId = record.id;
    _points
      ..clear()
      ..addAll(record.path);
    // The time the app was closed is not counted (like a pause), and the
    // first new fix starts a new segment. A checkpoint from before moving
    // time was saved counts as all moving.
    final moving = record.movingSeconds ?? record.durationSeconds;
    _clock = RunClock(
      elapsedMs: record.durationSeconds * Duration.millisecondsPerSecond,
      movingMs: moving * Duration.millisecondsPerSecond,
    );
    _breakSegment = record.path.isNotEmpty;
    state.value = RunState(
      phase: RunPhase.recording,
      type: record.type,
      startedAt: record.startedAt,
      elapsedSeconds: record.durationSeconds,
      movingSeconds: moving,
      distanceMeters: record.distanceMeters,
      path: List<RunPoint>.unmodifiable(_points),
    );
    _listen();
    await _checkpointNow();
    return true;
  }

  void pause() {
    final s = state.value;
    if (s.phase != RunPhase.recording) return;
    _clock.stop(DateTime.now(), movingUntil: _movingUntil);
    state.value = RunState(
      phase: RunPhase.paused,
      type: s.type,
      startedAt: s.startedAt,
      elapsedSeconds: _clock.elapsedSeconds,
      movingSeconds: _clock.movingSeconds,
      distanceMeters: s.distanceMeters,
      path: s.path,
      lastPosition: s.lastPosition,
    );
    _ticker?.cancel();
    _ticker = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
  }

  void resumePaused() {
    final s = state.value;
    if (s.phase != RunPhase.paused) return;
    _breakSegment = _points.isNotEmpty;
    // Movement before the pause must not count after it.
    _lastMovementAt = null;
    state.value = RunState(
      phase: RunPhase.recording,
      type: s.type,
      startedAt: s.startedAt,
      elapsedSeconds: s.elapsedSeconds,
      movingSeconds: s.movingSeconds,
      distanceMeters: s.distanceMeters,
      path: s.path,
      lastPosition: s.lastPosition,
    );
    _startTimers();
  }

  /// The run so far, without stopping anything. The save screen shows it
  /// while the recorder stays paused, so "Resume" can still continue.
  RunRecord snapshot() {
    final now = DateTime.now();
    if (state.value.phase == RunPhase.recording) {
      _clock.advance(now, movingUntil: _movingUntil);
      state.value = _copyWith(
        state.value,
        elapsedSeconds: _clock.elapsedSeconds,
        movingSeconds: _clock.movingSeconds,
      );
    }
    final s = state.value;
    return RunRecord(
      id: _activeId ?? newRunId(),
      userId: '',
      type: s.type,
      startedAt: s.startedAt ?? now,
      endedAt: now,
      distanceMeters: s.distanceMeters,
      durationSeconds: s.elapsedSeconds,
      movingSeconds: s.movingSeconds,
      path: List<RunPoint>.of(_points),
    );
  }

  /// Stops recording and returns the finished run (not yet saved).
  RunRecord finish() {
    final record = snapshot();
    _teardown();
    state.value = const RunState(phase: RunPhase.finished);
    return record;
  }

  /// Throws the run away, including its checkpoint row.
  Future<void> discard() async {
    final id = _activeId;
    _teardown();
    state.value = const RunState();
    if (id != null) await _onDiscarded(id);
    _activeId = null;
  }

  /// Back to the idle screen after the summary was saved or discarded.
  void reset() {
    if (state.value.phase == RunPhase.finished) {
      state.value = const RunState();
    }
  }

  void dispose() {
    _teardown();
    state.dispose();
  }

  /// Starts recording without GPS or timers, for tests.
  @visibleForTesting
  void beginForTest(RunActivityType type) {
    _reset();
    _activeId = newRunId();
    state.value = RunState(
      phase: RunPhase.recording,
      type: type,
      startedAt: DateTime.now(),
    );
  }

  /// Feeds one GPS fix in, as the position stream would.
  @visibleForTesting
  void handlePositionForTest(Position p) => _onPosition(p);

  // ---- GPS ---------------------------------------------------------------

  void _listen() {
    if (!_tracking) {
      _tracking = true;
      _onTrackingChanged?.call(true);
    }
    _lease?.release();
    _lease = _hub.acquire(
      _demand,
      _onPosition,
      onError: (e) => logDebug('Run recorder position error: $e'),
    );
    _startTimers();
  }

  void _startTimers() {
    _clock.start(DateTime.now());
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _checkpointTimer ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkpointNow(),
    );
  }

  void _onPosition(Position p) {
    final s = state.value;
    if (!s.isTracking) return;
    if (!p.accuracy.isFinite || p.accuracy > maxAccuracy) return;

    final time = p.timestamp.toLocal();
    final recording = s.phase == RunPhase.recording;

    // Distance from the last recorded point, and whether it is possible.
    final last = _points.isEmpty ? null : _points.last;
    final moved = last == null
        ? 0.0
        : Geolocator.distanceBetween(
            last.lat,
            last.lng,
            p.latitude,
            p.longitude,
          );
    if (recording &&
        !_breakSegment &&
        last != null &&
        !isPlausibleStep(moved, time.difference(last.time))) {
      // A false position: add no distance, and keep it out of the filter
      // so the map does not move toward it.
      logDebug('Run recorder: ignored a GPS jump of ${moved.round()} m');
      return;
    }

    // Every usable fix moves the smoothed position the camera follows,
    // also while paused or standing still.
    final smooth = _filter.update(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracy: p.accuracy,
      time: time,
    );
    final display = LatLng(smooth.latitude, smooth.longitude);
    final moving = isMoving(
      filteredSpeed: smooth.speed,
      reportedSpeed: p.speed,
    );

    if (!recording) {
      state.value = _copyWith(s, lastPosition: display);
      return;
    }

    // The path is made of smoothed positions: raw fixes a second apart
    // wander as much as a walking step, which zigzags the line and adds
    // distance that was never walked.
    final point = RunPoint(
      lat: smooth.latitude,
      lng: smooth.longitude,
      time: time,
    );

    if (_breakSegment) {
      _breakSegment = false;
      if (_points.isNotEmpty) {
        // First fix after a pause or restart: a new segment, no distance.
        _points.add(point);
        state.value = _copyWith(
          s,
          path: List<RunPoint>.unmodifiable(_points),
          lastPosition: display,
        );
        return;
      }
    }

    // A step counts only when it is bigger than the GPS error and the
    // filter agrees the user is moving; otherwise standing still with a
    // wandering 15 m fix would slowly add distance.
    final step = last == null
        ? 0.0
        : Geolocator.distanceBetween(
            last.lat,
            last.lng,
            smooth.latitude,
            smooth.longitude,
          );
    if (last != null && (step < minStepFor(p.accuracy) || !moving)) {
      if (moving) _lastMovementAt = time; // slow, but moving
      if (_points.length == 1 && !moving) {
        // Not started moving yet: the start follows the smoothed position
        // (the very first fix can be 10 m off), keeping its time.
        _points[0] = RunPoint(
          lat: smooth.latitude,
          lng: smooth.longitude,
          time: last.time,
        );
        state.value = _copyWith(
          s,
          path: List<RunPoint>.unmodifiable(_points),
          lastPosition: display,
        );
        return;
      }
      state.value = _copyWith(s, lastPosition: display);
      return;
    }

    _points.add(point);
    _lastMovementAt = time;
    state.value = _copyWith(
      s,
      distanceMeters: s.distanceMeters + _segmentLength(),
      path: List<RunPoint>.unmodifiable(_points),
      lastPosition: display,
    );
  }

  double _segmentLength() {
    if (_points.length < 2) return 0;
    final a = _points[_points.length - 2];
    final b = _points.last;
    return Geolocator.distanceBetween(a.lat, a.lng, b.lat, b.lng);
  }

  void _onTick() {
    final s = state.value;
    if (s.phase != RunPhase.recording) return;
    _clock.advance(DateTime.now(), movingUntil: _movingUntil);
    state.value = _copyWith(
      s,
      elapsedSeconds: _clock.elapsedSeconds,
      movingSeconds: _clock.movingSeconds,
    );
  }

  Future<void> _checkpointNow() async {
    final s = state.value;
    final id = _activeId;
    if (id == null || !s.isTracking || s.startedAt == null) return;
    await _onCheckpoint(
      RunRecord(
        id: id,
        userId: '',
        type: s.type,
        startedAt: s.startedAt!,
        endedAt: DateTime.now(),
        distanceMeters: s.distanceMeters,
        durationSeconds: s.elapsedSeconds,
        movingSeconds: s.movingSeconds,
        path: List<RunPoint>.of(_points),
      ),
    );
  }

  void _teardown() {
    _lease?.release();
    _lease = null;
    if (_tracking) {
      _tracking = false;
      _onTrackingChanged?.call(false);
    }
    _ticker?.cancel();
    _ticker = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    _points.clear();
    _lastMovementAt = null;
    _clock = RunClock();
    _breakSegment = false;
    _filter.reset();
  }

  void _reset() {
    _teardown();
    _activeId = null;
  }

  RunState _copyWith(
    RunState s, {
    int? elapsedSeconds,
    int? movingSeconds,
    double? distanceMeters,
    List<RunPoint>? path,
    LatLng? lastPosition,
  }) {
    return RunState(
      phase: s.phase,
      type: s.type,
      startedAt: s.startedAt,
      elapsedSeconds: elapsedSeconds ?? s.elapsedSeconds,
      movingSeconds: movingSeconds ?? s.movingSeconds,
      distanceMeters: distanceMeters ?? s.distanceMeters,
      path: path ?? s.path,
      lastPosition: lastPosition ?? s.lastPosition,
    );
  }
}

final runRecorderProvider = Provider<RunRecorder>((ref) {
  final repo = ref.watch(runRepositoryProvider);
  final recorder = RunRecorder(
    onCheckpoint: (record) => repo.saveCheckpoint(record),
    onDiscarded: (id) => repo.discardCheckpoint(id),
    onTrackingChanged: (tracking) {
      final geofence = ref.read(geofenceServiceProvider);
      tracking ? geofence.holdPrecise() : geofence.releasePrecise();
    },
  );
  ref.onDispose(recorder.dispose);
  return recorder;
});
