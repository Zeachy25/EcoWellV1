import 'dart:convert';

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../../../core/google_routes_config.dart';
import '../../../core/logger.dart';
import '../domain/route_models.dart';
import 'ors_routing_service.dart' show RoutingException, TravelMode;

/// Walking and cycling directions from the Google Routes API
/// (`directions/v2:computeRoutes`). The result has the same shape as an
/// openrouteservice route, so the navigation screen treats both alike:
/// one point list, steps that point into it, and a final "arrive" step.
class GoogleRoutesService {
  GoogleRoutesService({http.Client? client}) : _client = client;

  final http.Client? _client;

  static const _url =
      'https://routes.googleapis.com/directions/v2:computeRoutes';

  /// Only the fields the app uses (Google bills by field mask tier).
  static const _fieldMask =
      'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline,'
      'routes.legs.steps.distanceMeters,routes.legs.steps.staticDuration,'
      'routes.legs.steps.polyline.encodedPolyline,'
      'routes.legs.steps.navigationInstruction';

  Future<RouteInfo> route({
    required LatLng from,
    required LatLng to,
    TravelMode mode = TravelMode.walking,
  }) async {
    if (!GoogleRoutesConfig.isSet) {
      throw RoutingException('Google directions are not set up.');
    }

    final body = jsonEncode({
      'origin': _waypoint(from),
      'destination': _waypoint(to),
      'travelMode': switch (mode) {
        TravelMode.walking => 'WALK',
        TravelMode.cycling => 'BICYCLE',
        TravelMode.driving => 'DRIVE',
      },
      'languageCode': 'en',
      'units': 'METRIC',
    });

    final http.Response res;
    try {
      final uri = Uri.parse(_url);
      const timeout = Duration(seconds: 15);
      final headers = {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': GoogleRoutesConfig.apiKey,
        'X-Goog-FieldMask': _fieldMask,
      };
      final client = _client;
      res = await (client == null
              ? http.post(uri, headers: headers, body: body)
              : client.post(uri, headers: headers, body: body))
          .timeout(timeout);
    } catch (e) {
      logDebug('Google routes network error: $e');
      throw RoutingException(
        'Could not reach the routing service. Check your connection.',
      );
    }

    if (res.statusCode != 200) {
      logDebug('Google routes error ${res.statusCode}: ${res.body}');
      throw RoutingException(switch (res.statusCode) {
        400 => 'Could not plan a route to this place.',
        401 || 403 => 'The Google routes key is not allowed to do this.',
        429 => 'Too many route requests right now. Please try again soon.',
        _ => 'Could not get directions right now.',
      });
    }

    try {
      return parseGoogleRoute(utf8.decode(res.bodyBytes));
    } on RoutingException {
      rethrow;
    } catch (e) {
      logDebug('Google routes parse error: $e');
      throw RoutingException('Could not read the route. Please try again.');
    }
  }

  static Map<String, dynamic> _waypoint(LatLng p) => {
    'location': {
      'latLng': {'latitude': p.latitude, 'longitude': p.longitude},
    },
  };
}

/// Turns a computeRoutes response into a [RouteInfo]. Public for tests.
RouteInfo parseGoogleRoute(String body) {
  final data = jsonDecode(body);
  final routes = data is Map ? data['routes'] : null;
  if (routes is! List || routes.isEmpty) {
    // Google answers {} when there is no route between the two points.
    throw RoutingException('No route was found to this place.');
  }
  final r = Map<String, dynamic>.from(routes.first as Map);

  final points = <LatLng>[];
  final steps = <RouteStep>[];
  for (final leg in (r['legs'] as List<dynamic>? ?? const [])) {
    if (leg is! Map) continue;
    for (final s in (leg['steps'] as List<dynamic>? ?? const [])) {
      if (s is! Map) continue;
      final encoded = (s['polyline'] as Map?)?['encodedPolyline'] as String?;
      final stepPoints = encoded == null ? <LatLng>[] : decodePolyline(encoded);
      if (stepPoints.isEmpty) continue;

      // A step starts where the last one ended: share that point.
      var start = points.length;
      if (points.isNotEmpty && _same(points.last, stepPoints.first)) {
        start = points.length - 1;
        points.addAll(stepPoints.skip(1));
      } else {
        points.addAll(stepPoints);
      }

      final nav = s['navigationInstruction'];
      final maneuver = nav is Map ? nav['maneuver'] as String? : null;
      // Google adds hints on later lines ("Destination will be on the
      // right"); the banner shows the first line only.
      final text = (nav is Map ? nav['instructions'] as String? : null) ?? '';
      final firstLine = text.split('\n').first.trim();
      steps.add(
        RouteStep(
          instruction: firstLine.isNotEmpty
              ? firstLine
              : (steps.isEmpty ? 'Head to your destination' : 'Continue'),
          distance: (s['distanceMeters'] as num?)?.toDouble() ?? 0,
          duration: _seconds(s['staticDuration']),
          type: maneuverType(maneuver),
          startIndex: start,
          endIndex: points.length - 1,
        ),
      );
    }
  }

  // No step geometry: use the overview line, without turn-by-turn steps.
  if (points.length < 2) {
    final encoded = (r['polyline'] as Map?)?['encodedPolyline'] as String?;
    points
      ..clear()
      ..addAll(encoded == null ? const <LatLng>[] : decodePolyline(encoded));
    steps.clear();
  }
  if (points.length < 2) {
    throw RoutingException('No route was found to this place.');
  }

  // Same as openrouteservice: the last step is the arrival.
  final last = points.length - 1;
  steps.add(
    RouteStep(
      instruction: 'Arrive at your destination',
      distance: 0,
      duration: 0,
      type: 10,
      startIndex: last,
      endIndex: last,
    ),
  );

  // Measures the line, for a response without a total distance.
  final measured = RouteInfo(
    points: points,
    distanceMeters: 0,
    durationSeconds: 0,
    steps: const [],
  ).polylineLength;
  return RouteInfo(
    points: points,
    distanceMeters: (r['distanceMeters'] as num?)?.toDouble() ?? measured,
    durationSeconds: _seconds(r['duration']),
    steps: steps,
    provider: RouteProvider.google,
  );
}

/// Google maneuver names -> the openrouteservice numbers the screen uses.
int maneuverType(String? maneuver) => switch (maneuver) {
  'TURN_LEFT' => 0,
  'TURN_RIGHT' => 1,
  'TURN_SHARP_LEFT' => 2,
  'TURN_SHARP_RIGHT' => 3,
  'TURN_SLIGHT_LEFT' || 'RAMP_LEFT' => 4,
  'TURN_SLIGHT_RIGHT' || 'RAMP_RIGHT' => 5,
  'ROUNDABOUT_LEFT' || 'ROUNDABOUT_RIGHT' => 7,
  'UTURN_LEFT' || 'UTURN_RIGHT' => 9,
  'DEPART' => 11,
  'FORK_LEFT' => 12,
  'FORK_RIGHT' => 13,
  _ => 6, // STRAIGHT, NAME_CHANGE, MERGE, FERRY, unknown
};

/// "123s" or "12.5s" -> seconds.
double _seconds(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String && v.endsWith('s')) {
    return double.tryParse(v.substring(0, v.length - 1)) ?? 0;
  }
  return 0;
}

bool _same(LatLng a, LatLng b) =>
    (a.latitude - b.latitude).abs() < 1e-7 &&
    (a.longitude - b.longitude).abs() < 1e-7;

/// Decodes a Google encoded polyline (precision 5).
List<LatLng> decodePolyline(String encoded) {
  final out = <LatLng>[];
  var index = 0;
  var lat = 0;
  var lng = 0;
  while (index < encoded.length) {
    for (var coord = 0; coord < 2; coord++) {
      var shift = 0;
      var result = 0;
      int b;
      do {
        if (index >= encoded.length) return out;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      if (coord == 0) {
        lat += delta;
      } else {
        lng += delta;
      }
    }
    out.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return out;
}
