import 'package:ecowell/features/geofence/data/geofence_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  GeofencePower choose({
    GeofencePower current = GeofencePower.precise,
    double? nearest,
    bool needsPrecise = false,
  }) => GeofenceService.choosePower(
    current: current,
    nearestMeters: nearest,
    needsPrecise: needsPrecise,
  );

  group('GeofenceService.choosePower', () {
    test('saves battery when every place is far away', () {
      expect(choose(nearest: 5000), GeofencePower.saving);
    });

    test('is precise near a place', () {
      expect(
        choose(current: GeofencePower.saving, nearest: 120),
        GeofencePower.precise,
      );
      expect(
        choose(current: GeofencePower.saving, nearest: 500),
        GeofencePower.precise,
      );
    });

    test('keeps the current mode between 500 and 600 m (no flip-flop)', () {
      expect(
        choose(current: GeofencePower.saving, nearest: 550),
        GeofencePower.saving,
      );
      expect(
        choose(current: GeofencePower.precise, nearest: 550),
        GeofencePower.precise,
      );
    });

    test('a visit, run or directions always get precise GPS', () {
      expect(
        choose(
          current: GeofencePower.saving,
          nearest: 9000,
          needsPrecise: true,
        ),
        GeofencePower.precise,
      );
    });

    test('is precise until the first fix shows the distance', () {
      expect(
        choose(current: GeofencePower.saving, nearest: null),
        GeofencePower.precise,
      );
    });
  });
}
