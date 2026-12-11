import '../../weather/domain/weather_advice.dart';
import '../../weather/domain/weather_models.dart';

/// When the assistant suggests going to a green space: around the time
/// the user usually visits, and only when the weather then is good for
/// being outside (no rain, not too hot, UV not too high).

/// The hour the user usually starts a visit (0-23), from their visit start
/// times: the 2-hour window with the most visits. Null with fewer than 3
/// visits, or when no window has at least 2 of them (no habit yet).
int? usualVisitHour(List<DateTime> starts) {
  if (starts.length < 3) return null;
  final perHour = List<int>.filled(24, 0);
  for (final t in starts) {
    perHour[t.hour]++;
  }
  var bestHour = -1;
  var bestCount = 0;
  for (var h = 0; h < 24; h++) {
    final count = perHour[h] + perHour[(h + 1) % 24];
    if (count > bestCount) {
      bestCount = count;
      // The earlier hour of the pair that has visits.
      bestHour = perHour[h] > 0 ? h : (h + 1) % 24;
    }
  }
  return bestCount >= 2 ? bestHour : null;
}

/// A suggestion to send now: which slot it fills today (sent once per
/// slot) and a line for the assistant explaining why now.
class SuggestionPlan {
  const SuggestionPlan({required this.slot, required this.reason});

  /// "2026-12-09 usual", "2026-12-09 am" or "2026-12-09 pm".
  final String slot;

  /// For the assistant, e.g. "It is about an hour before the time the user
  /// usually visits a green space (around 4 PM). The weather then looks
  /// good for being outside: 29°C, no rain expected."
  final String reason;
}

/// Without a habit yet: mornings and late afternoons.
const _defaultWindows = [(6, 10, 'am'), (15, 18, 'pm')];

/// Whether [now] is a good moment to suggest a visit, and why.
///
/// - With a usual hour: from 1 hour before it until the end of it
///   (usual 4 PM: 3:00-4:59 PM).
/// - Without one: 6-10 AM and 3-6 PM.
/// Only when the forecast for that time is good for being outside
/// ([isGoodOutdoorHour]); without a forecast, the current weather decides.
SuggestionPlan? planSuggestion({
  required DateTime now,
  required int? usualHour,
  List<WeatherHour> forecast = const [],
  WeatherData? current,
}) {
  final day =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';

  if (usualHour != null) {
    final from = usualHour - 1;
    if (now.hour < from || now.hour > usualHour) return null;
    final at = DateTime(now.year, now.month, now.day, usualHour);
    final weather = _weatherAt(at, forecast, current);
    if (weather == null) return null;
    final lead = now.hour < usualHour
        ? 'It is about an hour before the time the user usually visits a '
              'green space (around ${formatHour(at)}).'
        : 'It is around the time the user usually visits a green space '
              '(${formatHour(at)}).';
    return SuggestionPlan(
      slot: '$day usual',
      reason: '$lead The weather then looks good for being outside: $weather.',
    );
  }

  for (final (from, to, name) in _defaultWindows) {
    if (now.hour < from || now.hour >= to) continue;
    final at = DateTime(now.year, now.month, now.day, now.hour);
    final weather = _weatherAt(at, forecast, current);
    if (weather == null) return null;
    return SuggestionPlan(
      slot: '$day $name',
      reason:
          'The user has no usual visit time yet. The weather right now looks '
          'good for being outside: $weather.',
    );
  }
  return null;
}

/// "29°C, no rain expected" when the hour [at] is good for being outside;
/// null when it is not (or nothing is known).
String? _weatherAt(DateTime at, List<WeatherHour> forecast, WeatherData? now) {
  for (final h in forecast) {
    if (h.time.year == at.year &&
        h.time.month == at.month &&
        h.time.day == at.day &&
        h.time.hour == at.hour) {
      if (!isGoodOutdoorHour(h)) return null;
      return '${h.temperatureC.round()}°C, '
          '${h.precipitationProbability}% chance of rain';
    }
  }
  if (now == null) return null;
  // Same limits as the forecast check (isGoodOutdoorHour).
  final good = !now.isWet &&
      now.feelsLikeC < kHotFeelsLikeC &&
      now.uvIndex < kHighUvIndex &&
      now.isDay;
  if (!good) return null;
  return '${now.tempC.round()}°C, ${now.description.toLowerCase()}';
}
