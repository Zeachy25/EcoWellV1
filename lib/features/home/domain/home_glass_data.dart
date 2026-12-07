import 'package:geolocator/geolocator.dart';

import '../../dashboard/domain/dashboard_models.dart';
import '../../map/domain/green_space.dart';

/// The one place Home suggests right now: the nearest quiet place (Quiet
/// Score 4 or more, from at least one rating). Without quiet places it
/// takes the nearest place; without a location, the quietest.
GreenSpace? pickSuggestedPlace(List<GreenSpace> spaces, Position? position) {
  if (spaces.isEmpty) return null;
  double? dist(GreenSpace s) => position == null
      ? null
      : Geolocator.distanceBetween(
          position.latitude,
          position.longitude,
          s.lat,
          s.lng,
        );
  bool quiet(GreenSpace s) =>
      (s.quietScoreAvg ?? 0) >= 4 && s.quietRatingCount > 0;
  final pool = spaces.where(quiet).toList();
  final list = [...(pool.isNotEmpty ? pool : spaces)]
    ..sort((a, b) {
      final da = dist(a), db = dist(b);
      if (da != null && db != null) return da.compareTo(db);
      return (b.quietScoreAvg ?? 0).compareTo(a.quietScoreAvg ?? 0);
    });
  return list.first;
}

/// Metres from [position] to [s], or null without a location.
double? distanceTo(GreenSpace s, Position? position) => position == null
    ? null
    : Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        s.lat,
        s.lng,
      );

/// Visits that started this week (Monday to Sunday, local time).
int visitsThisWeek(List<VisitRecord> recent, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final monday = today.subtract(Duration(days: today.weekday - 1));
  return recent.where((v) => !v.entryTime.toLocal().isBefore(monday)).length;
}

/// "Good morning" / "Good afternoon" / "Good evening".
String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 12) return 'Good morning';
  if (h < 18) return 'Good afternoon';
  return 'Good evening';
}
