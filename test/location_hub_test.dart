import 'dart:async';

import 'package:ecowell/core/services/location_hub.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

Position _fix(double lat) => Position(
  latitude: lat,
  longitude: 126.2,
  timestamp: DateTime(2026, 12, 4),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

const _saving = LocationDemand(
  accuracy: LocationAccuracy.medium,
  interval: Duration(seconds: 30),
  distanceFilter: 50,
);
const _nav = LocationDemand(
  accuracy: LocationAccuracy.bestForNavigation,
  interval: Duration(seconds: 1),
);

void main() {
  group('combine', () {
    test('takes the strictest accuracy, interval and distance', () {
      final c = LocationHub.combine([_saving, _nav])!;
      expect(c.accuracy, LocationAccuracy.bestForNavigation);
      expect(c.interval, const Duration(seconds: 1));
      expect(c.distanceFilter, 0);
    });

    test('the newest notification wins', () {
      const a = ForegroundNotificationConfig(
        notificationTitle: 'a',
        notificationText: 'a',
      );
      const b = ForegroundNotificationConfig(
        notificationTitle: 'b',
        notificationText: 'b',
      );
      final c = LocationHub.combine([
        const LocationDemand(
          accuracy: LocationAccuracy.high,
          interval: Duration(seconds: 5),
          notification: a,
        ),
        _nav,
        const LocationDemand(
          accuracy: LocationAccuracy.best,
          interval: Duration(seconds: 1),
          notification: b,
        ),
      ])!;
      expect(identical(c.notification, b), isTrue);
    });

    test('reduced accuracy never beats a precise one', () {
      final c = LocationHub.combine([
        const LocationDemand(
          accuracy: LocationAccuracy.reduced,
          interval: Duration(seconds: 5),
        ),
        _saving,
      ])!;
      expect(c.accuracy, LocationAccuracy.medium);
    });

    test('no demand means no GPS', () {
      expect(LocationHub.combine(const []), isNull);
    });
  });

  group('LocationHub', () {
    late List<StreamController<Position>> opened;
    late List<LocationSettings> settings;
    late LocationHub hub;

    setUp(() {
      opened = [];
      settings = [];
      hub = LocationHub(
        open: (s) {
          settings.add(s);
          final c = StreamController<Position>();
          opened.add(c);
          return c.stream;
        },
      );
    });

    test('restarts the GPS only when the combined settings change', () {
      final geofence = hub.acquire(_saving, (_) {});
      expect(opened, hasLength(1));

      geofence.update(_saving); // same: nothing to do
      expect(opened, hasLength(1));

      final nav = hub.acquire(_nav, (_) {});
      expect(opened, hasLength(2));
      expect(settings.last.accuracy, LocationAccuracy.bestForNavigation);

      // Leaving directions goes back to the geofence's own settings (the
      // battery bug: before, the 1 s stream stayed on).
      nav.release();
      expect(opened, hasLength(3));
      expect(hub.running, _saving);

      geofence.release();
      expect(hub.running, isNull);
      expect(opened.last.hasListener, isFalse);
    });

    test('every lease gets every fix until it is released', () async {
      final a = <double>[];
      final b = <double>[];
      final leaseA = hub.acquire(_nav, (p) => a.add(p.latitude));
      hub.acquire(_nav, (p) => b.add(p.latitude));

      opened.last.add(_fix(1));
      await Future<void>.delayed(Duration.zero);
      leaseA.release();
      opened.last.add(_fix(2));
      await Future<void>.delayed(Duration.zero);

      expect(a, [1]);
      expect(b, [1, 2]);
    });
  });
}
