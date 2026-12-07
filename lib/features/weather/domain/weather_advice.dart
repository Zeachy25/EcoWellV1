import 'weather_models.dart';

/// Hours worth suggesting for a visit: daylight, no rain, UV below "very
/// high" (6) and not too hot.
bool isGoodOutdoorHour(WeatherHour h) {
  final wet = (h.code >= 51 && h.code <= 67) ||
      (h.code >= 80 && h.code <= 82) ||
      h.code >= 95;
  final daylight = h.time.hour >= 5 && h.time.hour < 19;
  return daylight &&
      !wet &&
      h.precipitationProbability < 40 &&
      h.uvIndex < 6 &&
      h.temperatureC < 33;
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
      if (!h.time.isBefore(start) && h.time.day == now.day) h,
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

/// Short version of [WeatherData.tip] for one line on Home.
String shortWeatherTip(WeatherData w) {
  if (w.code >= 95) return 'Storms around · try breathing indoors';
  if (w.isWet) return 'Wet outside · bring an umbrella';
  if (w.uvIndex >= 8) return 'UV is very high · go early or late';
  if (w.tempC >= 33) return 'Hot today · pick a shady place';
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
