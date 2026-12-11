import 'package:geolocator/geolocator.dart';

import '../../dashboard/domain/dashboard_models.dart';
import '../../map/domain/green_space.dart';

/// How close two places must be (metres) to count as "about as near": then
/// the quieter one is shown.
const nearestTieMeters = 50.0;

/// The place Home shows as "Nearest green space": the closest one. When two
/// are about as near (within [nearestTieMeters]) the quieter one wins.
/// Without a location it takes the quietest (rated) place.
GreenSpace? pickNearestPlace(List<GreenSpace> spaces, Position? position) {
  if (spaces.isEmpty) return null;
  double quiet(GreenSpace s) =>
      s.quietRatingCount > 0 ? (s.quietScoreAvg ?? 0) : 0;
  if (position == null) {
    return ([...spaces]..sort((a, b) => quiet(b).compareTo(quiet(a)))).first;
  }
  double dist(GreenSpace s) => Geolocator.distanceBetween(
    position.latitude,
    position.longitude,
    s.lat,
    s.lng,
  );
  final byDistance = [...spaces]
    ..sort((a, b) => dist(a).compareTo(dist(b)));
  final nearest = dist(byDistance.first);
  final tied = byDistance.where((s) => dist(s) - nearest <= nearestTieMeters);
  return tied.reduce((best, s) => quiet(s) > quiet(best) ? s : best);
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
