/// Which barangay of Mati City a pin is in, from the official boundaries
/// kept in the app. Works offline, and does not depend on the names a map
/// service gives (those are often wrong for small areas).
library;

import 'dart:math' as math;

import '../data/mati_areas.dart';
import '../data/mati_barangays.g.dart';

typedef _Ring = List<(double lat, double lng)>;

/// A pin just outside every shape (on the beach, or on a border line) still
/// belongs to the nearest barangay within this distance.
const _edgeMeters = 150.0;

const _metersPerDegree = 111320.0;

final Map<String, List<_Ring>> _shapes = {
  for (final MapEntry(:key, :value) in matiBarangayRings.entries)
    key: [for (final ring in value) _decode(ring)],
};

/// The barangay at a point, or null outside Mati City.
String? matiBarangayAt(double lat, double lng) {
  String? nearest;
  var nearestMeters = _edgeMeters;
  for (final MapEntry(key: name, value: rings) in _shapes.entries) {
    for (final ring in rings) {
      if (_contains(ring, lat, lng)) return name;
      final d = _distance(ring, lat, lng);
      if (d < nearestMeters) {
        nearestMeters = d;
        nearest = name;
      }
    }
  }
  return nearest;
}

/// The nearest known purok, sitio or village of the same barangay, or null
/// when none is close enough. Areas have one point each (no borders), so
/// near the edge of two areas this can be the neighbour.
String? matiAreaAt(double lat, double lng, String barangay) {
  final kx = _metersPerDegree * math.cos(lat * math.pi / 180);
  String? nearest;
  var best = double.infinity;
  for (final (name, inBarangay, aLat, aLng, reach) in matiAreas) {
    if (inBarangay != barangay) continue;
    final dx = (aLng - lng) * kx;
    final dy = (aLat - lat) * _metersPerDegree;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d <= reach && d < best) {
      best = d;
      nearest = name;
    }
  }
  return nearest;
}

/// The name for a pin in Mati City: "Urban Poor, Dahican" when the area is
/// known, else "Dahican, Mati City". Null outside the city.
({String name, String address})? matiPlaceName(double lat, double lng) {
  final barangay = matiBarangayAt(lat, lng);
  if (barangay == null) return null;
  final area = matiAreaAt(lat, lng, barangay);
  final city = '$barangay, Mati City';
  return (
    name: area == null ? city : '$area, $barangay',
    address: area == null
        ? '$city, Davao Oriental'
        : '$area, $city, Davao Oriental',
  );
}

/// True when a saved place name should not be used for a pin: it says
/// another barangay, or only the barangay while the area is known.
bool isPoorPlaceName(String placeName, double lat, double lng) {
  if (namesOtherBarangay(placeName, lat, lng)) return true;
  final barangay = matiBarangayAt(lat, lng);
  return barangay != null &&
      placeName.trim() == '$barangay, Mati City' &&
      matiAreaAt(lat, lng, barangay) != null;
}

/// True when a saved place name says another barangay than the one the pin
/// is in, like "Sandigan, Bobon" for a pin in Dahican.
bool namesOtherBarangay(String placeName, double lat, double lng) {
  final here = matiBarangayAt(lat, lng);
  if (here == null) return false;
  final parts = [
    for (final p in placeName.split(',')) p.trim().toLowerCase(),
  ];
  if (parts.contains(here.toLowerCase())) return false;
  return matiBarangayRings.keys.any((b) => parts.contains(b.toLowerCase()));
}

bool _contains(_Ring ring, double lat, double lng) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final (aLat, aLng) = ring[i];
    final (bLat, bLng) = ring[j];
    if ((aLat > lat) != (bLat > lat) &&
        lng < (bLng - aLng) * (lat - aLat) / (bLat - aLat) + aLng) {
      inside = !inside;
    }
  }
  return inside;
}

/// Metres from a point to the nearest edge of [ring].
double _distance(_Ring ring, double lat, double lng) {
  final kx = _metersPerDegree * math.cos(lat * math.pi / 180);
  var best = double.infinity;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final ax = (ring[j].$2 - lng) * kx;
    final ay = (ring[j].$1 - lat) * _metersPerDegree;
    final dx = (ring[i].$2 - lng) * kx - ax;
    final dy = (ring[i].$1 - lat) * _metersPerDegree - ay;
    final len = dx * dx + dy * dy;
    final t = len == 0 ? 0.0 : (-(ax * dx + ay * dy) / len).clamp(0.0, 1.0);
    final x = ax + t * dx;
    final y = ay + t * dy;
    best = math.min(best, math.sqrt(x * x + y * y));
  }
  return best;
}

/// Reads an encoded polyline with 5 decimals.
_Ring _decode(String text) {
  final ring = <(double, double)>[];
  var i = 0;
  var lat = 0;
  var lng = 0;
  int next() {
    var shift = 0;
    var value = 0;
    int b;
    do {
      b = text.codeUnitAt(i++) - 63;
      value |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    return (value & 1) != 0 ? ~(value >> 1) : value >> 1;
  }

  while (i < text.length) {
    lat += next();
    lng += next();
    ring.add((lat / 1e5, lng / 1e5));
  }
  return ring;
}
