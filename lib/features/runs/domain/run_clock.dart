/// Counts a Quick Run's time from the wall clock instead of adding 1 per
/// timer tick. Android delays or skips timer ticks while the screen is off,
/// and every lost tick used to be a lost second; here a late tick simply
/// adds the real time since the previous one.
///
/// Two totals are kept: elapsed time (everything except pauses) and moving
/// time (the part of it the user was moving). The recorder says until when
/// the user counts as moving ([advance]'s `movingUntil`), and only the part
/// of each interval before that moment is added to moving time.
class RunClock {
  RunClock({int elapsedMs = 0, int movingMs = 0})
    : _elapsedMs = elapsedMs,
      _movingMs = movingMs;

  int _elapsedMs;
  int _movingMs;

  /// When time was last added; null while stopped (idle or paused).
  DateTime? _since;

  bool get isRunning => _since != null;

  int get elapsedSeconds => _elapsedMs ~/ Duration.millisecondsPerSecond;
  int get movingSeconds => _movingMs ~/ Duration.millisecondsPerSecond;

  /// Starts (or resumes) counting from [now]. Time before it is not added,
  /// so a pause or an app restart never counts.
  void start(DateTime now) => _since ??= now;

  /// Adds the time from the previous call up to [now]. The part before
  /// [movingUntil] also counts as moving time.
  void advance(DateTime now, {DateTime? movingUntil}) {
    final since = _since;
    if (since == null) return;
    final ms = now.difference(since).inMilliseconds;
    _since = now;
    if (ms <= 0) return; // the phone clock went back: add nothing
    _elapsedMs += ms;
    if (movingUntil != null) {
      final moving = movingUntil.difference(since).inMilliseconds;
      _movingMs += moving.clamp(0, ms);
    }
  }

  /// Adds the time up to [now] and stops counting (pause or finish).
  void stop(DateTime now, {DateTime? movingUntil}) {
    advance(now, movingUntil: movingUntil);
    _since = null;
  }
}
