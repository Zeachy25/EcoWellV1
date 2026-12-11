import 'package:ecowell/features/ai/domain/suggestion_timing.dart';
import 'package:ecowell/features/weather/domain/weather_models.dart';
import 'package:flutter_test/flutter_test.dart';

WeatherHour _hour(DateTime t, {int code = 1, int rain = 10, double temp = 29}) =>
    WeatherHour(
      time: t,
      temperatureC: temp,
      code: code,
      precipitationProbability: rain,
      uvIndex: 3,
    );

void main() {
  final day = DateTime(2026, 12, 9);
  DateTime at(int h, [int m = 0]) =>
      DateTime(day.year, day.month, day.day, h, m);

  group('usual visit time', () {
    test('the 2-hour window with the most visits', () {
      final starts = [
        DateTime(2026, 12, 1, 16, 10),
        DateTime(2026, 12, 3, 16, 40),
        DateTime(2026, 12, 5, 17, 5),
        DateTime(2026, 12, 6, 7, 30),
      ];
      expect(usualVisitHour(starts), 16);
    });

    test('no habit yet with fewer than 3 visits', () {
      expect(usualVisitHour([at(16), at(16)]), isNull);
    });

    test('no habit when every visit is at a different time', () {
      expect(usualVisitHour([at(6), at(11), at(19)]), isNull);
    });
  });

  group('when to suggest', () {
    final good = [for (var h = 6; h < 19; h++) _hour(at(h))];

    test('an hour before the usual time, when the weather then is good', () {
      final plan = planSuggestion(now: at(15, 20), usualHour: 16, forecast: good);
      expect(plan?.slot, '2026-12-09 usual');
      expect(plan?.reason, contains('usually visits'));
    });

    test('not hours before or after the usual time', () {
      expect(planSuggestion(now: at(9), usualHour: 16, forecast: good), isNull);
      expect(planSuggestion(now: at(18), usualHour: 16, forecast: good), isNull);
    });

    test('not when it will rain at the usual time', () {
      final wet = [
        for (final h in good)
          h.time.hour == 16 ? _hour(h.time, code: 63, rain: 80) : h,
      ];
      expect(planSuggestion(now: at(15, 30), usualHour: 16, forecast: wet), isNull);
    });

    test('not when it is too hot', () {
      final hot = [
        for (final h in good)
          h.time.hour == 16 ? _hour(h.time, temp: 35) : h,
      ];
      expect(planSuggestion(now: at(16), usualHour: 16, forecast: hot), isNull);
    });

    test('without a habit: mornings and late afternoons with good weather', () {
      expect(planSuggestion(now: at(7), usualHour: null, forecast: good)?.slot,
          '2026-12-09 am');
      expect(planSuggestion(now: at(16), usualHour: null, forecast: good)?.slot,
          '2026-12-09 pm');
      expect(planSuggestion(now: at(12), usualHour: null, forecast: good), isNull);
    });

    test('without a forecast, nothing is suggested unless current weather is known', () {
      expect(planSuggestion(now: at(15, 30), usualHour: 16), isNull);
    });
  });
}
