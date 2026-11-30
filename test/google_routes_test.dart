import 'dart:convert';

import 'package:ecowell/features/navigation/data/google_routes_service.dart';
import 'package:ecowell/features/navigation/data/ors_routing_service.dart';
import 'package:ecowell/features/navigation/domain/route_models.dart';
import 'package:ecowell/features/navigation/domain/route_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Google's polyline encoding (precision 5), for building test responses.
String _encode(List<LatLng> points) {
  final out = StringBuffer();
  var lastLat = 0;
  var lastLng = 0;
  void value(int v) {
    var x = v < 0 ? ~(v << 1) : v << 1;
    while (x >= 0x20) {
      out.writeCharCode((0x20 | (x & 0x1f)) + 63);
      x >>= 5;
    }
    out.writeCharCode(x + 63);
  }

  for (final p in points) {
    final lat = (p.latitude * 1e5).round();
    final lng = (p.longitude * 1e5).round();
    value(lat - lastLat);
    value(lng - lastLng);
    lastLat = lat;
    lastLng = lng;
  }
  return out.toString();
}

Map<String, dynamic> _step(List<LatLng> pts, String maneuver, String text) => {
  'distanceMeters': 100,
  'staticDuration': '80s',
  'polyline': {'encodedPolyline': _encode(pts)},
  'navigationInstruction': {'maneuver': maneuver, 'instructions': text},
};

void main() {
  test('decodes Google\'s documented polyline example', () {
    final pts = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(pts.length, 3);
    expect(pts[0].latitude, closeTo(38.5, 1e-5));
    expect(pts[0].longitude, closeTo(-120.2, 1e-5));
    expect(pts[2].latitude, closeTo(43.252, 1e-5));
    expect(pts[2].longitude, closeTo(-126.453, 1e-5));
  });

  test('maps Google maneuvers to the screen\'s turn codes', () {
    expect(maneuverType('TURN_LEFT'), 0);
    expect(maneuverType('TURN_RIGHT'), 1);
    expect(maneuverType('TURN_SLIGHT_LEFT'), 4);
    expect(maneuverType('DEPART'), 11);
    expect(maneuverType('NAME_CHANGE'), 6);
    expect(maneuverType(null), 6);
  });

  group('parseGoogleRoute', () {
    const a = LatLng(6.95500, 126.21660);
    const b = LatLng(6.95600, 126.21660);
    const c = LatLng(6.95600, 126.21760);
    const d = LatLng(6.95700, 126.21760);

    final body = jsonEncode({
      'routes': [
        {
          'distanceMeters': 300,
          'duration': '240s',
          'legs': [
            {
              'steps': [
                _step([a, b], 'DEPART', 'Head north'),
                _step([b, c], 'TURN_RIGHT', 'Turn right onto Dahican Rd'),
                _step(
                  [c, d],
                  'TURN_LEFT',
                  'Turn left\nDestination will be on the right',
                ),
              ],
            },
          ],
        },
      ],
    });

    test('joins step lines into one route with matching indexes', () {
      final r = parseGoogleRoute(body);
      expect(r.provider, RouteProvider.google);
      expect(r.distanceMeters, 300);
      expect(r.durationSeconds, 240);
      expect(r.points.length, 4); // shared corners are not repeated
      expect(r.steps.map((s) => s.startIndex), [0, 1, 2, 3]);
      expect(r.steps.map((s) => s.endIndex), [1, 2, 3, 3]);
      expect(r.steps.map((s) => s.type), [11, 1, 0, 10]);
      expect(r.steps[2].instruction, 'Turn left'); // first line only
      expect(r.steps.last.instruction, 'Arrive at your destination');
    });

    test('works with the existing progress logic', () {
      final r = parseGoogleRoute(body);
      // Halfway along the first step: the next turn is "Turn right".
      final p = computeProgress(r, const LatLng(6.95550, 126.21660));
      expect(p.stepIndex, 0);
      expect(r.steps[p.stepIndex + 1].type, 1);
      expect(p.offRouteMeters, lessThan(1));
    });
  });

  test('no route from Google is a readable error', () {
    expect(
      () => parseGoogleRoute('{}'),
      throwsA(
        isA<RoutingException>().having(
          (e) => e.message,
          'message',
          'No route was found to this place.',
        ),
      ),
    );
  });
}
