import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/home/domain/home_glass_data.dart';
import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:ecowell/features/weather/domain/weather_advice.dart';
import 'package:ecowell/features/weather/domain/weather_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

GreenSpace _space(
  String id,
  double lat, {
  double? quiet,
  int ratings = 0,
}) => GreenSpace(
  id: id,
  name: id,
  lat: lat,
  lng: 126.2,
  boundary: const [],
  quietScoreAvg: quiet,
  quietRatingCount: ratings,
);

Position _at(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026, 12, 4),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

WeatherHour _hour(
  int h, {
  double uv = 2,
  int code = 1,
  int rain = 0,
  double temp = 28,
}) => WeatherHour(
  time: DateTime(2026, 12, 4, h),
  temperatureC: temp,
  code: code,
  precipitationProbability: rain,
  uvIndex: uv,
);

VisitRecord _visit(DateTime at) => VisitRecord(
  placeName: 'Park',
  entryTime: at,
  exitTime: at.add(const Duration(minutes: 30)),
  preScore: 10,
  postScore: 6,
  reduction: 4,
);

void main() {
  group('pickNearestPlace', () {
    final near = _space('near', 6.95);
    final quietFar = _space('quietFar', 7.05, quiet: 4.6, ratings: 3);
    final quietNear = _space('quietNear', 6.96, quiet: 4.2, ratings: 1);
    final here = _at(6.95, 126.2);

    test('the nearest place wins, even over a quieter one farther away', () {
      expect(pickNearestPlace([quietNear, quietFar, near], here)?.id, 'near');
    });

    test('about as near (within 50 m): the quieter one', () {
      // 0.0003 degrees of latitude is about 33 m.
      final quietNextDoor = _space('next', 6.9503, quiet: 4.5, ratings: 2);
      expect(
        pickNearestPlace([near, quietNextDoor], here)?.id,
        'next',
      );
    });

    test('without a location, the quietest', () {
      expect(
        pickNearestPlace([near, quietNear, quietFar], null)?.id,
        'quietFar',
      );
    });

    test('a score with no ratings does not count as quiet', () {
      final unrated = _space('unrated', 6.95, quiet: 5);
      expect(pickNearestPlace([unrated, quietFar], null)?.id, 'quietFar');
    });

    test('no places, nothing', () {
      expect(pickNearestPlace(const [], here), isNull);
    });
  });

  test('visitsThisWeek counts from Monday', () {
    final thursday = DateTime(2026, 12, 3, 9); // a Thursday
    final visits = [
      _visit(DateTime(2026, 12, 3, 8)),
      _visit(DateTime(2026, 11, 30, 18)), // Monday
      _visit(DateTime(2026, 11, 29, 18)), // Sunday before
    ];
    expect(visitsThisWeek(visits, thursday), 2);
  });

  group('bestTimeOutside', () {
    final morning = DateTime(2026, 12, 4, 8, 20);

    test('good now, UV too high later', () {
      final hours = [_hour(8), _hour(9), _hour(10, uv: 7), _hour(11, uv: 9)];
      expect(
        bestTimeOutside(hours, morning),
        'Best time outside: before 10 AM',
      );
    });

    test('bad now, good later', () {
      final hours = [_hour(8, code: 61, rain: 80), _hour(9, rain: 60), _hour(16)];
      expect(bestTimeOutside(hours, morning), 'Best time outside: after 4 PM');
    });

    test('good the whole day', () {
      expect(
        bestTimeOutside([_hour(8), _hour(9), _hour(10)], morning),
        'Good time to go outside now',
      );
    });

    test('nothing good left, or no hours: no line', () {
      expect(bestTimeOutside([_hour(8, temp: 35), _hour(9, uv: 10)], morning),
          isNull);
      expect(bestTimeOutside(const [], morning), isNull);
    });

    test('night hours are never suggested', () {
      final evening = DateTime(2026, 12, 4, 19, 30);
      expect(bestTimeOutside([_hour(19), _hour(20)], evening), isNull);
    });
  });

  test('formatHour and uvLabel', () {
    expect(formatHour(DateTime(2026, 1, 1, 0)), '12 AM');
    expect(formatHour(DateTime(2026, 1, 1, 12)), '12 PM');
    expect(formatHour(DateTime(2026, 1, 1, 16)), '4 PM');
    expect(uvLabel(9.2), 'UV 9 · very high');
    expect(uvLabel(1), 'UV 1 · low');
  });
}
