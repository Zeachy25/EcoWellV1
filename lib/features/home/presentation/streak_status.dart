/// A streak lives for 24 hours after the last visit. Visit again inside that
/// window and it grows; let the window close and it ends.
const Duration kStreakWindow = Duration(hours: 24);

/// Where a streak stands right now.
///
///  * doneToday -> visited earlier today, the 24-hour window is still open
///  * atRisk    -> last visit was on an earlier day, the window is still open
///                 (visit before it closes to keep the streak)
///  * lost      -> more than 24 hours since the last visit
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

  // Window still open. A clock a little behind the server gives a negative
  // elapsed time, which is treated as open too.
  if (n.difference(l) < kStreakWindow) {
    final sameDay = n.year == l.year && n.month == l.month && n.day == l.day;
    if (sameDay) return StreakStatus.doneToday;
    return streak > 0 ? StreakStatus.atRisk : StreakStatus.none;
  }

  // Window closed. If the server already reset the count to 0, a past best of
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

/// Time left before the 24-hour window closes, or null if unknown.
Duration? streakTimeLeft(DateTime? lastVisit, {DateTime? now}) {
  if (lastVisit == null) return null;
  final left = lastVisit
      .toLocal()
      .add(kStreakWindow)
      .difference(now ?? DateTime.now());
  return left.isNegative ? Duration.zero : left;
}

/// "23 h", "5 h 20 min" or "40 min".
String formatTimeLeft(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h >= 1) return m == 0 ? '$h h' : '$h h $m min';
  return '${d.inMinutes < 1 ? 1 : d.inMinutes} min';
}