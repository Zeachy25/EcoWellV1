import 'dart:async';
import 'dart:convert';

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../../core/logger.dart';
import '../domain/route_models.dart';

/// Walking and cycling directions from the Google Routes API, through the
/// `route` Edge Function (it holds the Google key and a daily limit per
/// user). The result is one point list, steps that point into it, and a
/// final "arrive" step.
class GoogleRoutesService {
  GoogleRoutesService({FunctionsClient? functions}) : _functions = functions;

  final FunctionsClient? _functions;

  static const _timeout = Duration(seconds: 25);

  Future<RouteInfo> route({
    required LatLng from,
    required LatLng to,
    TravelMode mode = TravelMode.walking,
  }) async {
    final Object? data;
    try {
      final response = await (_functions ?? supabase.functions)
          .invoke(
            'route',
            body: {
              'origin': {'lat': from.latitude, 'lng': from.longitude},
              'destination': {'lat': to.latitude, 'lng': to.longitude},
              'mode': mode.name,
            },
          )
          .timeout(_timeout);
      data = response.data;
    } on FunctionException catch (e) {
      logDebug('Route function error ${e.status}: ${e.details}');
      throw RoutingException(routeErrorMessage(routeErrorCode(e)));
    } on TimeoutException {
      throw RoutingException(routeErrorMessage('timeout'));
    } catch (e) {
      // Supabase itself could not be reached: the phone is offline.
      logDebug('Route request failed: $e');
      throw RoutingException(routeErrorMessage('offline'));
    }

    try {
      return parseGoogleRoute(data);
    } on RoutingException {
      rethrow;
    } catch (e) {
      logDebug('Google routes parse error: $e');
      throw RoutingException('Could not read the route. Please try again.');
    }
  }
}

/// The `code` from the function's JSON error body. Public for tests.
String routeErrorCode(FunctionException error) {
  var details = error.details;
  if (details is String) {
    try {
      details = jsonDecode(details);
    } catch (_) {
      // Plain text, not JSON: the HTTP status below decides.
    }
  }
  if (details is Map && details['code'] is String) {
    return details['code'] as String;
  }
  return switch (error.status) {
    0 => 'offline',
    401 => 'unauthorized',
    429 => 'rate_limited',
    504 => 'timeout',
    _ => 'route_unavailable',
  };
}

/// What the screen shows for each error code. Public for tests.
String routeErrorMessage(String code) => switch (code) {
  'offline' => 'You appear to be offline. Check your connection and try again.',
  'timeout' => 'Getting directions took too long. Please try again.',
  'unauthorized' => 'Your session has expired. Please sign in again.',
  'rate_limited' =>
    "You've reached today's directions limit. Try again tomorrow, "
        'or open the place in Google Maps.',
  'too_far' => 'This place is too far for walking or cycling directions.',
  'no_route' => 'No route was found to this place.',
  'route_busy' => 'Directions are busy right now. Please try again soon.',
  _ =>
    'Directions are not available right now. Try again later, '
        'or open the place in Google Maps.',
};

/// Turns a computeRoutes response (decoded JSON, or its text) into a
/// [RouteInfo]. Public for tests.
RouteInfo parseGoogleRoute(Object? body) {
  final data = body is String ? jsonDecode(body) : body;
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

  // The last step is the arrival.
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
  );
}

/// Google maneuver names -> the maneuver numbers the screen uses.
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