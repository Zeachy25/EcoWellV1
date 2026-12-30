import 'dart:math' as math;

import 'package:exif/exif.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../map/domain/barangay_lookup.dart';
import '../../map/domain/geo_utils.dart';
import '../../map/domain/green_space.dart';

/// Where a photo was taken: read from the photo's own location data
/// (gallery), or from the phone's location when the photo was taken in
/// EcoWell's camera.
class PhotoSpot {
  const PhotoSpot({
    required this.lat,
    required this.lng,
    required this.fromCamera,
    this.takenAt,
    this.accuracy,
  });

  final double lat;
  final double lng;

  /// True when the location came from the phone at the shutter, false when
  /// it was read from the photo file.
  final bool fromCamera;

  /// When the photo was taken, if the photo says.
  final DateTime? takenAt;

  /// GPS accuracy in meters (camera photos only).
  final double? accuracy;
}

/// What the post's location becomes.
sealed class PhotoPlace {
  const PhotoPlace(this.spot);
  final PhotoSpot spot;
}

/// The photo was taken inside one of EcoWell's green spaces.
class PhotoInGreenSpace extends PhotoPlace {
  const PhotoInGreenSpace(super.spot, this.space);
  final GreenSpace space;
}

/// The photo was taken somewhere that is not a green space. [name] is a
/// short label ("Dahican, Mati City"), [address] the longer one.
class PhotoAtAddress extends PhotoPlace {
  const PhotoAtAddress(super.spot, {required this.name, this.address});
  final String name;
  final String? address;
}

/// The location saved inside a photo file, or null when there is none.
///
/// Read this from the photo the picker returned, before it is resized or
/// compressed: re-encoding can drop the location. On Android the system
/// photo picker removes the location unless the user allows it, and on
/// iOS the picker's Options › Location decides; both just give null here.
Future<PhotoSpot?> readPhotoSpot(XFile file) async {
  try {
    final tags = await readExifFromBytes(await file.readAsBytes());
    final lat = _coordinate(
      tags['GPS GPSLatitude'],
      tags['GPS GPSLatitudeRef'],
      negative: 'S',
    );
    final lng = _coordinate(
      tags['GPS GPSLongitude'],
      tags['GPS GPSLongitudeRef'],
      negative: 'W',
    );
    if (lat == null || lng == null) return null;
    // 0,0 is what some apps write when they have no fix.
    if (lat == 0 && lng == 0) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    return PhotoSpot(
      lat: lat,
      lng: lng,
      fromCamera: false,
      takenAt: _takenAt(
        tags['EXIF DateTimeOriginal'] ?? tags['Image DateTime'],
      ),
    );
  } catch (e) {
    logDebug('Could not read photo location: $e');
    return null;
  }
}

/// The first location found among [files], or null.
Future<PhotoSpot?> firstPhotoSpot(Iterable<XFile> files) async {
  for (final f in files) {
    final spot = await readPhotoSpot(f);
    if (spot != null) return spot;
  }
  return null;
}

/// The phone's location for a photo just taken in EcoWell's camera. Null
/// when location is off or not allowed (no prompt here), or the fix is too
/// rough to name a place (worse than 100 m).
Future<PhotoSpot?> currentPhotoSpot() async {
  final p = await LocationService.freshPositionIfPermitted();
  if (p == null || p.accuracy > 100) return null;
  return PhotoSpot(
    lat: p.latitude,
    lng: p.longitude,
    fromCamera: true,
    takenAt: DateTime.now(),
  );
}

/// Inside a green space -> that green space. Anywhere else -> the address
/// of the spot (from the phone's geocoder).
Future<PhotoPlace> resolvePhotoPlace(
  PhotoSpot spot,
  List<GreenSpace> spaces,
) async {
  final space = greenSpaceAt(spot.lat, spot.lng, spaces);
  if (space != null) return PhotoInGreenSpace(spot, space);
  final (name, address) = await _addressFor(spot.lat, spot.lng);
  return PhotoAtAddress(spot, name: name, address: address);
}

/// The green space whose geofence holds the point, or null. Uses the same
/// rule as the visit geofence: the boundary (10 m tolerance for GPS under
/// trees), or 50 m around the center for a place without one.
GreenSpace? greenSpaceAt(double lat, double lng, List<GreenSpace> spaces) {
  for (final s in spaces) {
    final double gap;
    if (s.boundary.length >= 3) {
      gap = distanceToPolygonMeters(lat, lng, s.boundary);
    } else {
      gap = math.max(
        0.0,
        Geolocator.distanceBetween(lat, lng, s.lat, s.lng) - 50,
      );
    }
    if (gap <= 10) return s;
  }
  return null;
}

/// A short name and a longer address for a point. In Mati City the name
/// comes from the areas and barangay boundaries kept in the app ("Urban
/// Poor, Dahican" or "Dahican, Mati City"); elsewhere from the phone's map service. Falls back to
/// "Photo location" when the geocoder has nothing (for example offline).
Future<(String, String?)> _addressFor(double lat, double lng) async {
  final mati = matiPlaceName(lat, lng);
  if (mati != null) return (mati.name, mati.address);
  try {
    // geocoding 5.x: the functions live on a Geocoding instance.
    final marks = await Geocoding()
        .placemarkFromCoordinates(lat, lng)
        .timeout(const Duration(seconds: 6)); // a slow lookup must not hang
    if (marks.isNotEmpty) {
      final p = marks.first;
      String? clean(String? s) {
        final t = s?.trim() ?? '';
        return t.isEmpty ? null : t;
      }

      final area = clean(p.subLocality);
      final town = clean(p.locality);
      final street = clean(p.street);
      final province = clean(p.subAdministrativeArea) ??
          clean(p.administrativeArea);
      final name = [?area, ?town].join(', ');
      final address = <String>{?street, ?area, ?town, ?province}.join(', ');
      return (
        name.isNotEmpty ? name : (clean(p.name) ?? 'Photo location'),
        address.isEmpty ? null : address,
      );
    }
  } catch (e) {
    logDebug('Could not look up the photo address: $e');
  }
  return ('Photo location', null);
}

/// Degrees from EXIF's degrees / minutes / seconds, negative for S or W.
double? _coordinate(IfdTag? value, IfdTag? ref, {required String negative}) {
  if (value == null) return null;
  final parts = value.values.toList();
  if (parts.length < 3) return null;
  double? part(Object? r) {
    final d = switch (r) {
      Ratio() => r.toDouble(),
      num() => r.toDouble(),
      _ => null,
    };
    return d != null && d.isFinite ? d : null;
  }

  final deg = part(parts[0]);
  final min = part(parts[1]);
  final sec = part(parts[2]);
  if (deg == null || min == null || sec == null) return null;
  var result = deg + min / 60 + sec / 3600;
  final r = ref?.printable.trim().toUpperCase() ?? '';
  if (r.startsWith(negative)) result = -result;
  return result;
}

/// "2026:12:13 07:42:10" -> DateTime (local), or null.
DateTime? _takenAt(IfdTag? tag) {
  final s = tag?.printable.trim() ?? '';
  final m = RegExp(
    r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(s);
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  if (v[0] < 1990) return null;
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}
