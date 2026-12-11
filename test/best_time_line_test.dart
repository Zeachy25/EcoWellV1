import 'package:ecowell/features/weather/domain/visit_habits.dart';
import 'package:ecowell/features/weather/domain/weather_advice.dart';
import 'package:ecowell/features/weather/domain/weather_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// A typical Mati day from [fromHour]: hot and high UV at midday, fine in
/// the early morning and late afternoon. [feels], [uv] and [rain] override
/// single hours.
List<WeatherHour> day(
  int fromHour, {
  Map<int, double> feels = const {},
  Map<int, double> uv = const {},
  Map<int, int> rain = const {},
}) => [
  for (var h = fromHour; h < 24 && h < fromHour + 12; h++)
    WeatherHour(
      time: DateTime(2026, 12, 11, h),
      temperatureC: 30,
      feelsLikeC: feels[h] ?? (h < 9 ? 29 : (h < 16 ? 37 : 31)),
      code: 1,
      precipitationProbability: rain[h] ?? 0,
      uvIndex:
          uv[h] ??
          (h < 7 || h > 17 ? 0 : (h < 9 || h >= 15 ? 3 : 9)),
    ),
];

VisitHabits habits(List<(int, int)> visits) => VisitHabits.from([
  for (final (i, (hour, reduction)) in visits.indexed)
    VisitSample(
      start: DateTime(2026, 12, 1 + i, hour, 10),
      reduction: reduction,
    ),
]);

final morning = habits([(6, 3), (6, 4), (6, 2), (7, 3), (6, 5), (17, 6)]);
final afternoon = habits([(16, 2), (16, 1), (16, 3), (17, 6), (17, 7), (6, 1)]);

void main() {
  test('feels-like decides heat, not air temperature', () {
    final h = WeatherHour(
      time: DateTime(2026, 12, 11, 16),
      temperatureC: 31, // air is fine...
      feelsLikeC: 38, // ...but it feels like "Extreme caution"
      code: 1,
      precipitationProbability: 0,
      uvIndex: 3,
    );
    expect(isGoodOutdoorHour(h), isFalse);
    expect(whyNotOutside(h), 'Too hot');
  });

  test('good now at the usual hour', () {
    expect(
      bestTimeLine(day(6), DateTime(2026, 12, 11, 6, 10), morning),
      "Good time now · it's your usual hour",
    );
    expect(
      bestTimeLine(day(16), DateTime(2026, 12, 11, 16, 5), afternoon),
      "Good time now · it's your usual hour",
    );
  });

  test('usual hour too hot: suggests the next good hour', () {
    expect(
      bestTimeLine(
        day(13, feels: {13: 34, 14: 34, 15: 34, 16: 34}),
        DateTime(2026, 12, 11, 13),
        afternoon,
      ),
      'Too hot at your usual 4 PM · try 5 PM',
    );
  });

  test('usual hour rainy', () {
    expect(
      bestTimeLine(
        day(13, rain: {16: 70}),
        DateTime(2026, 12, 11, 13),
        afternoon,
      ),
      'Rain likely at your usual 4 PM · try 5 PM',
    );
  });

  test('few visits: weather only', () {
    final few = habits([(6, 3), (6, 4)]);
    expect(
      bestTimeLine(day(11), DateTime(2026, 12, 11, 11), few),
      bestTimeOutside(day(11), DateTime(2026, 12, 11, 11)),
    );
  });

  test('no good hour today: null (Home shows the weather tip)', () {
    expect(
      bestTimeLine(
        day(9, rain: {for (var h = 0; h < 24; h++) h: 80}),
        DateTime(2026, 12, 11, 9),
        morning,
      ),
      isNull,
    );
  });

  test('habits survive the offline cache', () {
    final s = VisitSample(start: DateTime(2026, 12, 1, 6, 5), reduction: 4);
    final back = VisitSample.fromJson(s.toJson())!;
    expect(back.start.hour, 6);
    expect(back.reduction, 4);
  });
}
