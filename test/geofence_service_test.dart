import 'package:ecowell/features/geofence/data/geofence_service.dart';
import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// A square park, about 110 m on each side, around (14.6005, 121.0005).
const _park = GreenSpace(
  id: 'park',
  name: 'Square Park',
  lat: 14.6005,
  lng: 121.0005,
  boundary: [
    LatLng(14.6000, 121.0000),
    LatLng(14.6000, 121.0010),
    LatLng(14.6010, 121.0010),
    LatLng(14.6010, 121.0000),
  ],
);

Position _at(double lat, double lng, {double accuracy = 5}) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

final _inside = _at(14.6005, 121.0005);
final _edge = _at(14.6005, 121.00105); // ~5 m outside the east side
final _outside = _at(14.6005, 121.0015); // ~55 m outside
final _farAway = _at(14.7, 121.1); // kilometres away

void main() {
  late DateTime now;
  late GeofenceService service;
  late List<GeofenceEvent> events;

  setUp(() {
    now = DateTime(2026, 11, 28, 9);
    service = GeofenceService(
      loadSpaces: () async => const [_park],
      clock: () => now,
    )..updateSpaces(const [_park]);
    events = [];
    service.events.listen(events.add);
  });

  tearDown(() => service.dispose());

  Future<void> feed(Position p) async {
    service.handlePositionForTest(p);
    await Future<void>.delayed(Duration.zero); // let the stream deliver
  }

  test('entering the park starts a check-in once', () async {
    await feed(_inside);
    await feed(_inside);
    expect(events.map((e) => e.type), [GeofenceEventType.entered]);
    expect(events.single.space.id, 'park');
  });

  test('a fix with poor accuracy is ignored', () async {
    await feed(_at(14.6005, 121.0005, accuracy: 80));
    expect(events, isEmpty);
  });

  test('leaving ends the visit only after the dwell time', () async {
    await feed(_inside);
    await feed(_outside);
    expect(events.length, 1, reason: 'no exit before 5 s outside');

    now = now.add(const Duration(seconds: 6));
    await feed(_outside);
    expect(events.map((e) => e.type), [
      GeofenceEventType.entered,
      GeofenceEventType.exited,
    ]);

    now = now.add(const Duration(seconds: 6));
    await feed(_outside);
    expect(events.length, 2, reason: 'the exit is reported once');
  });

  test('standing just outside the edge does not end the visit', () async {
    await feed(_inside);
    await feed(_edge);
    now = now.add(const Duration(minutes: 1));
    await feed(_edge);
    expect(events.map((e) => e.type), [GeofenceEventType.entered]);
  });

  test('a drifting indoor reading does not count as leaving', () async {
    // ~25 m outside, but the reading itself is only good to 35 m.
    final drift = _at(14.6005, 121.00125, accuracy: 35);
    await feed(_inside);
    service.onVisitClosed(); // the visit was finished, still in the park
    await feed(drift);
    now = now.add(const Duration(seconds: 10));
    await feed(drift);
    await feed(_inside);
    expect(
      events.map((e) => e.type),
      [GeofenceEventType.entered],
      reason: 'drifting out and back in is not a new arrival',
    );
  });

  test('knows the place the user is standing in', () async {
    expect(service.currentPlace.value, isNull);
    await feed(_inside);
    expect(service.currentPlace.value?.id, _park.id);
    await feed(_edge); // at the edge: still counts as here
    expect(service.currentPlace.value?.id, _park.id);
    await feed(_outside);
    expect(service.currentPlace.value, isNull);
  });

  test('leaving needs more than the GPS error', () {
    expect(GeofenceService.leaveDistance(5), 10);
    expect(GeofenceService.leaveDistance(30), 30);
    expect(GeofenceService.leaveDistance(double.nan), 10);
  });

  test('coming back before the dwell time keeps the visit open', () async {
    await feed(_inside);
    await feed(_outside);
    now = now.add(const Duration(seconds: 3));
    await feed(_inside);
    now = now.add(const Duration(seconds: 10));
    await feed(_inside);
    expect(events.map((e) => e.type), [GeofenceEventType.entered]);
  });

  test(
    'after the visit closes and the user leaves, a new entry counts',
    () async {
      await feed(_inside);
      service.onVisitClosed();
      await feed(_farAway);
      await feed(_inside);
      expect(events.map((e) => e.type), [
        GeofenceEventType.entered,
        GeofenceEventType.entered,
      ]);
    },
  );

  test('no check-in starts while another visit is open', () async {
    service.setActivePlace('another-park');
    await feed(_inside);
    expect(events, isEmpty);
  });
}
