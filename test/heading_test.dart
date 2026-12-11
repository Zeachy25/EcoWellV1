import 'package:ecowell/core/utils/heading.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('coneHeading', () {
    test('a fresh compass reading wins over the route and GPS', () {
      expect(
        coneHeading(
          compass: 200,
          compassAge: const Duration(milliseconds: 100),
          routeBearing: 90,
          gpsCourse: 80,
        ),
        200,
      );
    });

    test('an old or missing compass falls back to the route, then GPS', () {
      expect(
        coneHeading(
          compass: 200,
          compassAge: const Duration(seconds: 3),
          routeBearing: 90,
          gpsCourse: 80,
        ),
        90,
      );
      expect(
        coneHeading(
          compass: null,
          compassAge: null,
          routeBearing: null,
          gpsCourse: 80,
        ),
        80,
      );
      expect(
        coneHeading(
          compass: null,
          compassAge: null,
          routeBearing: null,
          gpsCourse: null,
        ),
        isNull,
      );
    });

    test('negative compass headings are turned into 0..360', () {
      expect(
        coneHeading(
          compass: -90,
          compassAge: Duration.zero,
          routeBearing: null,
          gpsCourse: null,
        ),
        270,
      );
    });
  });

  group('coneHalfAngle', () {
    test('narrow when the compass is sure, wide when it is not', () {
      expect(coneHalfAngle(fromCompass: true, accuracyDegrees: 15), 20);
      expect(coneHalfAngle(fromCompass: true, accuracyDegrees: 30), 30);
      expect(coneHalfAngle(fromCompass: true, accuracyDegrees: 45), 45);
      expect(coneHalfAngle(fromCompass: true), 60); // needs calibration
      expect(coneHalfAngle(fromCompass: false), 35);
    });
  });

  group('turning', () {
    test('takes the short way across north', () {
      expect(shortestTurn(350, 10), 20);
      expect(shortestTurn(10, 350), -20);
      expect(shortestTurn(0, 180), 180);
    });

    test('smoothing moves part of the way and never overshoots', () {
      final h = smoothHeading(350, 10, 0.016, 0.2);
      expect(shortestTurn(350, h), greaterThan(0));
      expect(shortestTurn(h, 10), greaterThan(0));

      var x = 350.0;
      for (var i = 0; i < 120; i++) {
        x = smoothHeading(x, 10, 0.016, 0.2); // about 2 s at 60 fps
      }
      expect(shortestTurn(x, 10).abs(), lessThan(0.1));
    });
  });
}
