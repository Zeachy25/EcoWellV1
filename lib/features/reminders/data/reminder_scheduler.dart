import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/constants/pss4.dart';
import '../../../core/logger.dart';
import '../../../core/services/notification_service.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../visit/data/offline_visit_store.dart';
import '../domain/reminder_rules.dart';

/// The reminder switches, kept on the phone.
final reminderSettingsProvider =
    AsyncNotifierProvider<ReminderSettingsNotifier, ReminderSettings>(
      ReminderSettingsNotifier.new,
    );

class ReminderSettingsNotifier extends AsyncNotifier<ReminderSettings> {
  static const _daily = 'reminders.daily';
  static const _streak = 'reminders.streak';
  static const _followUp = 'reminders.followUp';

  @override
  Future<ReminderSettings> build() async {
    final p = await SharedPreferences.getInstance();
    const d = ReminderSettings();
    return ReminderSettings(
      daily: p.getBool(_daily) ?? d.daily,
      streak: p.getBool(_streak) ?? d.streak,
      followUp: p.getBool(_followUp) ?? d.followUp,
    );
  }

  /// Saves the settings and reschedules the reminders right away.
  Future<void> save(ReminderSettings s) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_daily, s.daily);
    await p.setBool(_streak, s.streak);
    await p.setBool(_followUp, s.followUp);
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
  static const testId = 910099;

  NotificationService get _notifications => NotificationService.instance;

  /// Chained, so an older run can never overwrite a newer plan.
  Future<void> _last = Future<void>.value();

  Future<void> reschedule() => _last = _last.then((_) => _reschedule());

  /// Finished visits still waiting to be uploaded: the server's list does
  /// not have them yet, but the user did go.
  Future<List<VisitFact>> _queuedVisits(DateTime Function(DateTime) wall) async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return const [];
    final queued = await _ref.read(offlineVisitStoreProvider).pending(uid);
    return [
      for (final v in queued)
        if (v.isFinished)
          VisitFact(
            wall(v.entryTime),
            v.preAnswers == null || v.postAnswers == null
                ? 0
                : pss4Total(v.preAnswers!) - pss4Total(v.postAnswers!),
          ),
    ];
  }

  Future<void> _reschedule() async {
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

      final queued = await _queuedVisits(wall);
      final plan = planReminders(
        now: wall(DateTime.now()),
        visits: [
          for (final v in data.recent)
            VisitFact(wall(v.entryTime), v.reduction),
          ...queued,
        ],
        // A visit waiting to upload already makes a streak of at least 1.
        streakCount: data.streakCount < 1 && queued.isNotEmpty
            ? 1
            : data.streakCount,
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
          // The server has not counted a queued visit yet: no number then.
          title: queued.isEmpty
              ? 'Your ${data.streakCount}-day streak ends tonight'
              : 'Your streak ends tonight',
          body: 'Visit a green space before midnight to keep it going.',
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

  /// Debug builds only: schedules a reminder one minute from now, the same
  /// way as the real ones. Returns the message to show the tester.
  Future<String> scheduleTest() async {
    await _notifications.init();
    if (!await _notifications.requestPermission()) {
      return 'Notifications are off for EcoWell. Allow them in your phone '
          'settings, then try again.';
    }
    await _notifications.scheduleReminder(
      id: testId,
      title: 'Test reminder',
      body: 'Scheduled reminders work on this phone.',
      at: tz.TZDateTime.now(
        NotificationService.manila,
      ).add(const Duration(minutes: 1)),
    );
    return await _notifications.isScheduled(testId)
        ? 'Test reminder set. Close the app and wait 1 to 2 minutes.'
        : 'The test reminder could not be scheduled. Check the debug console.';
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