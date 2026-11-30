import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/google_routes_config.dart';
import '../../../core/logger.dart';
import '../domain/route_models.dart';
import 'google_routes_service.dart';
import 'ors_routing_service.dart';

/// Picks the route source: Google Routes first (when its key is set), then
/// openrouteservice when Google fails or is not set up. Only when both fail
/// does the screen show its error (with "Open in Google Maps").
class DirectionsService {
  DirectionsService({GoogleRoutesService? google, OrsRoutingService? ors})
    : _google = google ?? GoogleRoutesService(),
      _ors = ors ?? OrsRoutingService();

  final GoogleRoutesService _google;
  final OrsRoutingService _ors;

  Future<RouteInfo> route({
    required LatLng from,
    required LatLng to,
    TravelMode mode = TravelMode.walking,
  }) async {
    if (GoogleRoutesConfig.isSet) {
      try {
        return await _google.route(from: from, to: to, mode: mode);
      } catch (e) {
        logDebug('Google route failed, trying openrouteservice: $e');
      }
    }
    return mode == TravelMode.walking
        ? _ors.bestWalkingRoute(from: from, to: to)
        : _ors.route(from: from, to: to, mode: mode);
  }
}
