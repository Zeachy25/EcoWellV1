import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../../../core/ors_config.dart';
import '../domain/route_models.dart';

/// An error with a message that is safe to show to the user.
class RoutingException implements Exception {
  RoutingException(this.message);
  final String message;

  @override
  String toString() => message;
}

enum TravelMode { walking, cycling, driving }

extension TravelModeX on TravelMode {
  String get orsProfile => switch (this) {
        TravelMode.walking => 'foot-walking',
        TravelMode.cycling => 'cycling-regular',
        TravelMode.driving => 'driving-car',
      };
}

/// Walking directions from openrouteservice (OpenStreetMap data).
class OrsRoutingService {
  static const _directionsUrl =
      'https://api.openrouteservice.org/v2/directions';
  static const turnPenaltyMeters = 40.0;
  static const _preferenceRecommended = 'recommended';
  static const _preferenceShortest = 'shortest';

  static double scoreRoute(RouteInfo route) =>
      route.distanceMeters + turnPenaltyMeters * route.steps.length;

  static RouteInfo pickBestRoute(RouteInfo recommended, RouteInfo shortest) =>
      scoreRoute(recommended) <= scoreRoute(shortest)
          ? recommended
          : shortest;

  Future<RouteInfo> walkingRoute({
    required LatLng from,
    required LatLng to,
  }) =>
      route(from: from, to: to, mode: TravelMode.walking);

  Future<RouteInfo> bestWalkingRoute({
    required LatLng from,
    required LatLng to,
  }) async {
    final errors = <RoutingException>[];

    Future<RouteInfo?> fetch(String preference) async {
      try {
        return await route(
          from: from,
          to: to,
          mode: TravelMode.walking,
          preference: preference,
        );
      } on RoutingException catch (e) {
        errors.add(e);
        return null;
      } catch (e) {
        debugPrint('ORS $preference request failed: $e');
        errors.add(RoutingException('Could not get directions right now.'));
        return null;
      }
    }

    final candidates = await Future.wait<RouteInfo?>([
      fetch(_preferenceRecommended),
      fetch(_preferenceShortest),
    ]);
    final recommended = candidates[0];
    final shortest = candidates[1];

    if (recommended == null && shortest == null) {
      if (errors.isNotEmpty) throw errors.first;
      throw RoutingException('Could not get directions right now.');
    }

    final chosen = recommended == null
        ? shortest!
        : shortest == null
            ? recommended
            : pickBestRoute(recommended, shortest);
    final chosenName = identical(chosen, recommended)
        ? _preferenceRecommended
        : _preferenceShortest;

    debugPrint(
      'ORS walking candidates: '
      'recommended=${_candidateSummary(recommended)}, '
      'shortest=${_candidateSummary(shortest)}, '
      'chosen=$chosenName',
    );

    return chosen;
  }

  static String _candidateSummary(RouteInfo? route) {
    if (route == null) return 'unavailable';
    return 'distance=${route.distanceMeters.toStringAsFixed(1)}m, '
        'steps=${route.steps.length}, '
        'score=${scoreRoute(route).toStringAsFixed(1)}';
  }

  Future<RouteInfo> route({
    required LatLng from,
    required LatLng to,
    TravelMode mode = TravelMode.walking,
    String preference = 'recommended',
  }) async {
    if (OrsConfig.apiKey.startsWith('YOUR_')) {
      throw RoutingException(
        'In-app directions are not set up yet. '
        'Add your openrouteservice key in lib/core/ors_config.dart.',
      );
    }

    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_directionsUrl/${mode.orsProfile}/geojson'),
            headers: {
              'Authorization': OrsConfig.apiKey,
              'Content-Type': 'application/json; charset=utf-8',
              'Accept': 'application/geo+json',
            },
            body: jsonEncode({
              'coordinates': [
                [from.longitude, from.latitude],
                [to.longitude, to.latitude],
              ],
              'preference': preference,
              'instructions': true,
              'instructions_format': 'text',
              'language': 'en',
              'units': 'm',
              'radiuses': [1000, 1000],
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      debugPrint('Routing network error: $e');
      throw RoutingException(
        'Could not reach the routing service. Check your connection.',
      );
    }

    if (res.statusCode == 200) {
      try {
        return _parse(utf8.decode(res.bodyBytes));
      } catch (e) {
        debugPrint('Routing parse error: $e');
        throw RoutingException('Could not read the route. Please try again.');
      }
    }

    debugPrint('Routing error ${res.statusCode}: ${res.body}');
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw RoutingException(
        'The routing key is not valid. Check lib/core/ors_config.dart.',
      );
    }
    if (res.statusCode == 429) {
      throw RoutingException(
        'Too many route requests right now. Please try again in a minute.',
      );
    }

    int? code;
    try {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final err = body is Map ? body['error'] : null;
      if (err is Map && err['code'] is num) code = (err['code'] as num).toInt();
    } catch (_) {}

    if (code == 2010) {
      throw RoutingException('No walking route was found near here.');
    }
    if (code == 2004) {
      throw RoutingException('This place is too far for walking directions.');
    }
    throw RoutingException('Could not get directions right now.');
  }

  RouteInfo _parse(String body) {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final features = data['features'] as List<dynamic>?;
    if (features == null || features.isEmpty) {
      throw const FormatException('No route feature returned');
    }

    final feature = features.first as Map<String, dynamic>;
    final geometry = feature['geometry'] as Map<String, dynamic>;
    final coords = geometry['coordinates'] as List<dynamic>;

    final points = [
      for (final c in coords)
        LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];

    final props = feature['properties'] as Map<String, dynamic>;
    final summary = props['summary'] as Map<String, dynamic>;

    final steps = <RouteStep>[];
    for (final seg in (props['segments'] as List<dynamic>? ?? const [])) {
      if (seg is! Map) continue;
      for (final s in (seg['steps'] as List<dynamic>? ?? const [])) {
        if (s is! Map) continue;
        final wp = s['way_points'];
        if (wp is! List || wp.length < 2) continue;

        steps.add(RouteStep(
          instruction: (s['instruction'] as String?) ?? '',
          distance: (s['distance'] as num?)?.toDouble() ?? 0,
          duration: (s['duration'] as num?)?.toDouble() ?? 0,
          type: (s['type'] as num?)?.toInt() ?? 6,
          name: s['name'] as String?,
          startIndex: (wp[0] as num).toInt(),
          endIndex: (wp[1] as num).toInt(),
        ));
      }
    }

    return RouteInfo(
      points: points,
      distanceMeters: (summary['distance'] as num).toDouble(),
      durationSeconds: (summary['duration'] as num).toDouble(),
      steps: steps,
    );
  }
}
