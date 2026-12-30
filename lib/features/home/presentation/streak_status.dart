/// A streak counts calendar days: visit on one day and again any time the
/// next day and it grows. It ends at midnight when a whole day passes
/// without a visit.
///
/// The moment a streak ends if there is no further visit: the midnight that
/// closes the day after [lastVisit].
DateTime streakEndsAt(DateTime lastVisit) {
  final l = lastVisit.toLocal();
  return DateTime(l.year, l.month, l.day + 2);
}

/// Where a streak stands right now.
///
///  * doneToday -> visited today, safe until midnight tomorrow
///  * atRisk    -> last visit was yesterday (visit before midnight to keep
///                 the streak)
///  * lost      -> a whole day passed without a visit
///  * none      -> no streak to keep or to lose
///  * unknown   -> the streak is above zero but the last visit time is not
///                 available (for example offline), so the stored number is
///                 trusted as is
enum StreakStatus { unknown, none, doneToday, atRisk, lost }

StreakStatus streakStatusFor({
  required int streak,
  required int longest,
  required DateTime? lastVisit,
  DateTime? now,
}) {
  if (lastVisit == null) {
    return streak > 0 ? StreakStatus.unknown : StreakStatus.none;
  }
  final n = now ?? DateTime.now();
  final l = lastVisit.toLocal();

  // A clock a little behind the server can put the last visit just after
  // now; that counts as today too.
  final today = DateTime(n.year, n.month, n.day);
  if (!l.isBefore(today)) return StreakStatus.doneToday;
  if (n.isBefore(streakEndsAt(l))) {
    return streak > 0 ? StreakStatus.atRisk : StreakStatus.none;
  }

  // A day was missed. If the server already reset the count to 0, a past best of
  // 2+ days still tells us a streak ended.
  return (streak > 0 || longest >= 2) ? StreakStatus.lost : StreakStatus.none;
}

/// The streak number to show as "current". A lost streak counts as 0 even if
/// the stored number has not been reset yet.
int shownStreak(StreakStatus status, int streak) {
  if (status == StreakStatus.lost) return 0;
  if (status == StreakStatus.doneToday && streak < 1) return 1;
  return streak;
}

/// Time left before the streak ends, or null if unknown.
Duration? streakTimeLeft(DateTime? lastVisit, {DateTime? now}) {
  if (lastVisit == null) return null;
  final left = streakEndsAt(lastVisit).difference(now ?? DateTime.now());
  return left.isNegative ? Duration.zero : left;
}

/// "23 h", "5 h 20 min" or "40 min".
String formatTimeLeft(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h >= 1) return m == 0 ? '$h h' : '$h h $m min';
  return '${d.inMinutes < 1 ? 1 : d.inMinutes} min';
}