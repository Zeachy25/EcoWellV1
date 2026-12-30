import 'visit_habits.dart';
import 'weather_models.dart';

/// Hours worth suggesting for a visit: daylight, no rain, UV below
/// [kHighUvIndex] (WHO "High") and a feels-like temperature below
/// [kHotFeelsLikeC] (PAGASA "Extreme caution" starts at a heat index of
/// 33°C). Feels-like is used, not air temperature: in humid weather 32°C
/// air can feel like 41°C.
bool isGoodOutdoorHour(WeatherHour h) => whyNotOutside(h) == null;

/// Why [h] is not a good hour to go outside, as a short phrase for Home
/// ("Rain likely", "UV high", "Too hot", "Dark"), or null when it is good.
String? whyNotOutside(WeatherHour h) {
  final wet = (h.code >= 51 && h.code <= 67) ||
      (h.code >= 80 && h.code <= 82) ||
      h.code >= 95;
  // Sunrise and sunset from the forecast; fixed hours only without it.
  final dark = h.isDay == null
      ? h.time.hour < 6 || h.time.hour >= 18
      : !h.isDay!;
  if (dark) return 'Dark';
  if (wet || h.precipitationProbability >= 40) return 'Rain likely';
  if (h.uvIndex >= kHighUvIndex) return 'UV high';
  if (h.heatC >= kHotFeelsLikeC) return 'Too hot';
  return null;
}

/// "10 AM", "4 PM".
String formatHour(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// One line about when to go outside, from the hourly forecast:
/// "Best time outside: before 10 AM", "Best time outside: after 4 PM",
/// "Good time to go outside now". Null when the forecast doesn't say
/// (no hours, night, or no good hour left today).
String? bestTimeOutside(List<WeatherHour> hours, DateTime now) {
  final start = DateTime(now.year, now.month, now.day, now.hour);
  final today = [
    for (final h in hours)
      if (!h.time.isBefore(start) && _sameDay(h.time, now)) h,
  ];
  if (today.isEmpty) return null;
  if (isGoodOutdoorHour(today.first)) {
    for (final h in today.skip(1)) {
      if (!isGoodOutdoorHour(h)) {
        return 'Best time outside: before ${formatHour(h.time)}';
      }
    }
    return 'Good time to go outside now';
  }
  for (final h in today.skip(1)) {
    if (isGoodOutdoorHour(h)) {
      return 'Best time outside: after ${formatHour(h.time)}';
    }
  }
  return null;
}

/// The "best time outside" line on Home and the forecast page, using the
/// user's own visits when there are enough of them ([VisitHabits]).
///
/// The weather always decides which hours are possible; habits only pick
/// among those hours and explain why:
/// - "Good time now · it's your usual hour"
/// - "Good time now · your calmest hour"
/// - "Your usual 6 AM visit looks good today"
/// - "Too hot at your usual 4 PM · try 5 PM"
/// - "Best around 5 PM · your calmest visits"
/// Otherwise (few visits, or no habit hour fits today) it is the weather
/// line from [bestTimeOutside]. Null when no hour today is good.
String? bestTimeLine(
  List<WeatherHour> hours,
  DateTime now,
  VisitHabits? habits,
) {
  final weatherOnly = bestTimeOutside(hours, now);
  if (habits == null || !habits.hasEnough) return weatherOnly;

  final start = DateTime(now.year, now.month, now.day, now.hour);
  final today = [
    for (final h in hours)
      if (!h.time.isBefore(start) && _sameDay(h.time, now)) h,
  ];
  final good = [
    for (final h in today)
      if (isGoodOutdoorHour(h)) h,
  ];
  if (good.isEmpty) return weatherOnly; // null: Home shows the weather tip

  bool near(int hour, int? target) =>
      target != null && (hour - target).abs() <= 1;
  final usual = habits.usualHour;
  final calmest = habits.calmestHour;

  // 1. Right now is good, and it is one of the user's hours.
  if (good.first.time.hour == now.hour) {
    if (near(now.hour, usual)) return "Good time now · it's your usual hour";
    if (near(now.hour, calmest)) return 'Good time now · your calmest hour';
  }

  // 2. The usual hour is still ahead today.
  if (usual != null && usual > now.hour) {
    WeatherHour? atUsual;
    for (final h in today) {
      if (h.time.hour == usual) atUsual = h;
    }
    if (atUsual != null) {
      final why = whyNotOutside(atUsual);
      if (why == null) {
        return 'Your usual ${formatHour(atUsual.time)} visit looks good today';
      }
      if (why != 'Dark') {
        // The good hour that fits the user best (ties: closest to usual).
        final later = [
          for (final h in good)
            if (h.time.hour > now.hour) h,
        ];
        if (later.isNotEmpty) {
          final pick = _best(later, habits, usual);
          return '$why at your usual ${formatHour(atUsual.time)} · '
              'try ${formatHour(pick.time)}';
        }
      }
    }
  }

  // 3. A good hour around the hour that calms the user most.
  if (calmest != null) {
    final around = [
      for (final h in good)
        if (near(h.time.hour, calmest) && h.time.hour > now.hour) h,
    ];
    if (around.isNotEmpty) {
      final pick = _best(around, habits, calmest);
      return 'Best around ${formatHour(pick.time)} · your calmest visits';
    }
  }

  return weatherOnly;
}

/// The hour in [hours] with the highest habit score; ties go to the one
/// closest to [target].
WeatherHour _best(List<WeatherHour> hours, VisitHabits habits, int target) {
  var best = hours.first;
  for (final h in hours.skip(1)) {
    final a = habits.scoreFor(h.time.hour);
    final b = habits.scoreFor(best.time.hour);
    if (a > b ||
        (a == b &&
            (h.time.hour - target).abs() < (best.time.hour - target).abs())) {
      best = h;
    }
  }
  return best;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// No good hour is left today (it is evening): the first good hour
/// tomorrow in the forecast, as "Best time outside: tomorrow 6 AM".
String? bestTimeTomorrow(List<WeatherHour> hours, DateTime now) {
  for (final h in hours) {
    if (_sameDay(h.time, now) || h.time.isBefore(now)) continue;
    if (isGoodOutdoorHour(h)) {
      return 'Best time outside: tomorrow ${formatHour(h.time)}';
    }
  }
  return null;
}

/// Short version of [WeatherData.tip] for one line on Home.
String shortWeatherTip(WeatherData w) {
  if (w.code >= 95) return 'Storms around · try breathing indoors';
  if (w.isWet) return 'Wet outside · bring an umbrella';
  // After dark there is no sun: no shade or UV advice.
  if (!w.isDay) return 'It\u2019s dark out · plan a visit for tomorrow';
  if (w.uvIndex >= 8) return 'UV is very high · go early or late';
  if (w.feelsLikeC >= kHotFeelsLikeC) return 'Hot today · pick a shady place';
  return 'Good conditions for a visit';
}

/// "UV 9 · very high" style label.
String uvLabel(double uv) {
  final v = uv.round();
  final level = v >= 11
      ? 'extreme'
      : v >= 8
      ? 'very high'
      : v >= 6
      ? 'high'
      : v >= 3
      ? 'moderate'
      : 'low';
  return 'UV $v · $level';
}
