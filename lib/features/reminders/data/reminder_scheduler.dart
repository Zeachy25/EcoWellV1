import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/logger.dart';
import '../../../core/services/notification_service.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../domain/reminder_rules.dart';

/// The reminder switches and quiet hours, kept on the phone.
final reminderSettingsProvider =
    AsyncNotifierProvider<ReminderSettingsNotifier, ReminderSettings>(
      ReminderSettingsNotifier.new,
    );

class ReminderSettingsNotifier extends AsyncNotifier<ReminderSettings> {
  static const _daily = 'reminders.daily';
  static const _streak = 'reminders.streak';
  static const _followUp = 'reminders.followUp';
  static const _quietStart = 'reminders.quietStart';
  static const _quietEnd = 'reminders.quietEnd';

  @override
  Future<ReminderSettings> build() async {
    final p = await SharedPreferences.getInstance();
    const d = ReminderSettings();
    return ReminderSettings(
      daily: p.getBool(_daily) ?? d.daily,
      streak: p.getBool(_streak) ?? d.streak,
      followUp: p.getBool(_followUp) ?? d.followUp,
      quietStartMinute: p.getInt(_quietStart) ?? d.quietStartMinute,
      quietEndMinute: p.getInt(_quietEnd) ?? d.quietEndMinute,
    );
  }

  /// Saves the settings and reschedules the reminders right away.
  Future<void> save(ReminderSettings s) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_daily, s.daily);
    await p.setBool(_streak, s.streak);
    await p.setBool(_followUp, s.followUp);
    await p.setInt(_quietStart, s.quietStartMinute);
    await p.setInt(_quietEnd, s.quietEndMinute);
    state = AsyncData(s);
    await ref.read(reminderSchedulerProvider).reschedule();
  }
}

/// Turns the visit history into scheduled phone reminders (FR-09).
/// Called when the main app opens, after a visit and when settings change.
class ReminderScheduler {
  ReminderScheduler(this._ref);

  final Ref _ref;

  static const dailyId = 910001;
  static const streakId = 910002;
  static const followUpId = 910003;

  NotificationService get _notifications => NotificationService.instance;

  Future<void> reschedule() async {
    try {
      // Also loads the time zones; safe to call more than once.
      await _notifications.init();
      final settings = await _ref.read(reminderSettingsProvider.future);
      await cancelAll();
      if (!settings.anyOn) return;

      final data = await _ref.read(dashboardProvider.future);
      final manila = NotificationService.manila;
      DateTime wall(DateTime t) {
        final m = tz.TZDateTime.from(t, manila);
        return DateTime(m.year, m.month, m.day, m.hour, m.minute);
      }

      final plan = planReminders(
        now: wall(DateTime.now()),
        visits: [
          for (final v in data.recent)
            VisitFact(wall(v.entryTime), v.reduction),
        ],
        streakCount: data.streakCount,
        settings: settings,
      );

      tz.TZDateTime at(DateTime wallTime) => tz.TZDateTime(
        manila,
        wallTime.year,
        wallTime.month,
        wallTime.day,
        wallTime.hour,
        wallTime.minute,
      );

      final daily = plan.dailyMinute;
      if (daily != null) {
        final now = tz.TZDateTime.now(manila);
        var first = tz.TZDateTime(
          manila,
          now.year,
          now.month,
          now.day,
          daily ~/ 60,
          daily % 60,
        );
        if (!first.isAfter(now)) first = first.add(const Duration(days: 1));
        await _notifications.scheduleReminder(
          id: dailyId,
          title: 'Time for some green?',
          body: 'A short visit to a green space can lower your stress.',
          at: first,
          daily: true,
        );
      }
      final streakAt = plan.streakAt;
      if (streakAt != null) {
        await _notifications.scheduleReminder(
          id: streakId,
          title: 'Your ${data.streakCount}-day streak ends tonight',
          body: 'Visit a green space today to keep it going.',
          at: at(streakAt),
        );
      }
      final followUpAt = plan.followUpAt;
      if (followUpAt != null) {
        await _notifications.scheduleReminder(
          id: followUpId,
          title: 'How are you feeling today?',
          body:
              'Yesterday was a tough one. A breathing exercise or a quieter '
              'spot may help.',
          at: at(followUpAt),
        );
      }
    } catch (e) {
      logDebug('Reminders not scheduled: $e');
    }
  }

  /// Cancels every reminder (also on sign-out).
  static Future<void> cancelAll() async {
    for (final id in const [dailyId, streakId, followUpId]) {
      await NotificationService.instance.cancelReminder(id);
    }
  }
}

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  ReminderScheduler.new,
);
