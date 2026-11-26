import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../../../core/ors_config.dart';

class DestinationGeocoderException implements Exception {
  DestinationGeocoderException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GeocodedDestination {
  const GeocodedDestination({
    required this.point,
    required this.label,
  });

  final LatLng point;
  final String? label;
}

/// Forward geocoding through ORS Pelias.
class DestinationGeocoder {
  static const _maxDistanceMeters = 300.0;

  Future<GeocodedDestination?> resolve({
    required String name,
    required String? address,
    required LatLng near,
  }) async {
    if (OrsConfig.apiKey.startsWith('YOUR_')) return null;

    final text = address == null || address.trim().isEmpty
        ? name
        : '$name, $address';

    final uri = Uri.https('api.openrouteservice.org', '/geocode/search', {
      'text': text,
      'size': '5',
      'layers': 'venue,address',
      'focus.point.lat': near.latitude.toStringAsFixed(6),
      'focus.point.lon': near.longitude.toStringAsFixed(6),
    });

    final http.Response res;
    try {
      res = await http
          .get(
            uri,
            headers: {
              'Authorization': OrsConfig.apiKey,
              'Accept': 'application/geo+json',
            },
          )
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('Destination geocoding network error: $e');
      throw DestinationGeocoderException(
        'Could not look up the destination right now.',
      );
    }

    if (res.statusCode != 200) {
      debugPrint('Destination geocoding error ${res.statusCode}: ${res.body}');
      throw DestinationGeocoderException(
        'Could not look up the destination right now.',
      );
    }

    try {
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final features = data['features'] as List<dynamic>? ?? const [];

      GeocodedDestination? best;
      var bestDistance = double.infinity;

      for (final item in features) {
        if (item is! Map) continue;
        final geometry = item['geometry'];
        if (geometry is! Map) continue;
        final coords = geometry['coordinates'];
        if (coords is! List || coords.length < 2) continue;

        final point = LatLng(
          (coords[1] as num).toDouble(),
          (coords[0] as num).toDouble(),
        );

        final distance = Geolocator.distanceBetween(
          near.latitude,
          near.longitude,
          point.latitude,
          point.longitude,
        );

        if (distance < bestDistance) {
          final props = item['properties'];
          bestDistance = distance;
          best = GeocodedDestination(
            point: point,
            label: props is Map ? props['label'] as String? : null,
          );
        }
      }

      if (best == null || bestDistance > _maxDistanceMeters) return null;
      return best;
    } catch (e) {
      debugPrint('Destination geocoding parse error: $e');
      throw DestinationGeocoderException(
        'Could not read the destination lookup result.',
      );
    }
  }
}
