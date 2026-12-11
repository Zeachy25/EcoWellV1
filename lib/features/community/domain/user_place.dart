/// A place a person added themselves, like Facebook's "custom place": a
/// name and a location (supabase/optional_place.sql, table user_places).
/// Usually found through the Google search in "Choose a place", else saved
/// at the phone's location. Shared, so others nearby can tag it too. Not one
/// of EcoWell's verified green spaces: no visits or stress checks there.
class UserPlace {
  const UserPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.address,
  });

  factory UserPlace.fromJson(Map<String, dynamic> j) => UserPlace(
    id: j['id'] as String,
    name: (j['name'] as String?)?.trim() ?? 'Place',
    lat: (j['lat'] as num).toDouble(),
    lng: (j['lng'] as num).toDouble(),
    address: switch ((j['address'] as String?)?.trim()) {
      final String a when a.isNotEmpty => a,
      _ => null,
    },
  );

  /// Null when [j] is not a usable place (missing or without a location).
  static UserPlace? tryParse(Object? j) {
    if (j is! Map) return null;
    final map = Map<String, dynamic>.from(j);
    if (map['id'] is! String || map['lat'] is! num || map['lng'] is! num) {
      return null;
    }
    return UserPlace.fromJson(map);
  }

  final String id;
  final String name;
  final double lat;
  final double lng;
  final String? address;
}

/// One result of the Google place search (place-search Edge Function).
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.placeId,
    required this.name,
    this.address = '',
    this.distanceMeters,
  });

  factory PlaceSuggestion.fromJson(Map<String, dynamic> j) => PlaceSuggestion(
    placeId: j['placeId'] as String,
    name: (j['name'] as String?) ?? '',
    address: (j['address'] as String?) ?? '',
    distanceMeters: (j['distanceMeters'] as num?)?.toDouble(),
  );

  final String placeId;
  final String name;
  final String address;
  final double? distanceMeters;
}
