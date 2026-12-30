/// Smart notification rules (FR-09), as pure functions so they can be tested.
///
/// All times are Philippine wall-clock times (Asia/Manila), passed in as
/// plain DateTime values; the scheduler converts them for the plugin.
library;

/// What the user turned on in Settings, and the quiet hours (minutes after
/// midnight). Quiet hours are fixed at 21:00 to 07:00 in the app, so no
/// reminder rings at night; they are not a setting.
class ReminderSettings {
  const ReminderSettings({
    this.daily = true,
    this.streak = true,
    this.followUp = true,
    this.quietStartMinute = 21 * 60,
    this.quietEndMinute = 7 * 60,
  });

  final bool daily;
  final bool streak;
  final bool followUp;
  final int quietStartMinute;
  final int quietEndMinute;

  bool get anyOn => daily || streak || followUp;

  ReminderSettings copyWith({
    bool? daily,
    bool? streak,
    bool? followUp,
    int? quietStartMinute,
    int? quietEndMinute,
  }) => ReminderSettings(
    daily: daily ?? this.daily,
    streak: streak ?? this.streak,
    followUp: followUp ?? this.followUp,
    quietStartMinute: quietStartMinute ?? this.quietStartMinute,
    quietEndMinute: quietEndMinute ?? this.quietEndMinute,
  );

  /// True when [minuteOfDay] falls inside the quiet hours.
  bool isQuiet(int minuteOfDay) {
    final start = quietStartMinute, end = quietEndMinute;
    if (start == end) return false;
    return start < end
        ? minuteOfDay >= start && minuteOfDay < end
        : minuteOfDay >= start || minuteOfDay < end;
  }
}

/// One past visit: when it started and its Stress Reduction Score.
class VisitFact {
  const VisitFact(this.start, this.reduction);
  final DateTime start;
  final int reduction;
}

/// When each reminder should fire. [dailyMinute] repeats every day; the
/// other two are one-off times (null = do not schedule).
class ReminderPlan {
  const ReminderPlan({
    this.dailyMinute,
    this.streakAt,
    this.followUpAt,
  });

  final int? dailyMinute;
  final DateTime? streakAt;
  final DateTime? followUpAt;
}

const _defaultDailyMinute = 7 * 60 + 30; // 7:30 am with no visit history
const _streakMinute = 16 * 60; // 4:00 pm: time left to go out before dark
const _followUpMinute = 10 * 60; // 10:00 the next morning

int _minuteOf(DateTime t) => t.hour * 60 + t.minute;
DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
DateTime _at(DateTime day, int minute) =>
    DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

/// The daily reminder: 30 minutes before the user's usual visit time (the
/// median start of the last 10 visits), moved out of the quiet hours.
int usualReminderMinute(List<VisitFact> visits, ReminderSettings s) {
  if (visits.isEmpty) return _outOfQuiet(_defaultDailyMinute, s);
  final recent = [...visits]..sort((a, b) => b.start.compareTo(a.start));
  final minutes = recent.take(10).map((v) => _minuteOf(v.start)).toList()
    ..sort();
  final median = minutes[minutes.length ~/ 2];
  return _outOfQuiet((median - 30 + 24 * 60) % (24 * 60), s);
}

int _outOfQuiet(int minute, ReminderSettings s) =>
    s.isQuiet(minute) ? s.quietEndMinute : minute;

ReminderPlan planReminders({
  required DateTime now,
  required List<VisitFact> visits,
  required int streakCount,
  required ReminderSettings settings,
}) {
  final latest = visits.isEmpty
      ? null
      : visits.reduce((a, b) => a.start.isAfter(b.start) ? a : b);

  // "Your streak ends tonight": a streak counts calendar days, so it ends at
  // midnight on the day after the last visit. Planned as soon as that visit
  // is finished, so it also fires when the user does not open EcoWell again.
  // The next visit replaces it.
  DateTime? streakAt;
  if (settings.streak && streakCount > 0 && latest != null) {
    final t = _at(
      _day(latest.start).add(const Duration(days: 1)),
      _streakMinute,
    );
    if (t.isAfter(now)) streakAt = t;
  }

  // A gentle check-in the morning after a visit where stress went up.
  DateTime? followUpAt;
  if (settings.followUp && latest != null && latest.reduction < 0) {
    final t = _at(
      _day(latest.start).add(const Duration(days: 1)),
      _outOfQuiet(_followUpMinute, settings),
    );
    if (t.isAfter(now)) followUpAt = t;
  }

  return ReminderPlan(
    dailyMinute: settings.daily ? usualReminderMinute(visits, settings) : null,
    streakAt: streakAt,
    followUpAt: followUpAt,
  );
}