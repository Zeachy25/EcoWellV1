import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// When to show "How's your stress today?" on Home.
///
/// Shown once a day until the user checks, except on visit days (the visit
/// already asks the same questions). × hides it for the day. After 3
/// dismissals in a row it eases back to every 3 days; a check resets that.
class StressReminder {
  StressReminder._();

  /// Dismissed this many days in a row: show only every [_easeDays] days.
  static const _easeAfter = 3;
  static const _easeDays = 3;

  static String get _uid =>
      Supabase.instance.client.auth.currentUser?.id ?? 'guest';
  static String get _checkedKey => 'stress_checked_on_$_uid';
  static String get _dismissedKey => 'stress_reminder_dismissed_on_$_uid';
  static String get _streakKey => 'stress_reminder_dismiss_streak_$_uid';

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parse(String? s) => s == null ? null : DateTime.tryParse(s);

  /// Whether to show the card now. [lastVisit] and [latestCheck] come from
  /// the data Home already has (either may be null).
  static Future<bool> shouldShow({
    DateTime? lastVisit,
    DateTime? latestCheck,
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final todayKey = _day(today);
    if (latestCheck != null && _day(latestCheck.toLocal()) == todayKey) {
      return false;
    }
    if (lastVisit != null && _day(lastVisit.toLocal()) == todayKey) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_checkedKey) == todayKey) return false;
    final dismissedOn = prefs.getString(_dismissedKey);
    if (dismissedOn == todayKey) return false;
    final streak = prefs.getInt(_streakKey) ?? 0;
    if (streak >= _easeAfter) {
      final last = _parse(dismissedOn);
      if (last != null &&
          DateTime(today.year, today.month, today.day).difference(last).inDays <
              _easeDays) {
        return false;
      }
    }
    return true;
  }

  /// × on the card: hidden for today; counts toward easing back.
  static Future<void> dismissed({DateTime? now}) async {
    final today = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final last = _parse(prefs.getString(_dismissedKey));
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final streak = prefs.getInt(_streakKey) ?? 0;
    // In a row = yesterday too, or the last time it was shown while easing.
    final inARow = last != null && (last == yesterday || streak >= _easeAfter);
    await prefs.setInt(_streakKey, inARow ? streak + 1 : 1);
    await prefs.setString(_dismissedKey, _day(today));
  }

  /// A stress check was saved: no reminder today, and back to daily.
  static Future<void> checkDone({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_checkedKey, _day(now ?? DateTime.now()));
    await prefs.setInt(_streakKey, 0);
  }
}
