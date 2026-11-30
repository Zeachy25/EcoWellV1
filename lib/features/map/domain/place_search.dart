import 'green_space.dart';

/// Search and filter rules for green spaces, shared by the Home search and
/// the Map screen so both find the same places for the same words.

/// True when [space] matches the typed [query]: its name, category,
/// address or description contains it (case-insensitive). An empty query
/// matches everything.
bool matchesPlaceQuery(GreenSpace space, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return space.name.toLowerCase().contains(q) ||
      space.categoryLabel.toLowerCase().contains(q) ||
      (space.address?.toLowerCase().contains(q) ?? false) ||
      (space.description?.toLowerCase().contains(q) ?? false);
}

/// [spaces] that match [query] and, when given, [category] (the raw
/// `category` value, e.g. "park"). Keeps the input order.
List<GreenSpace> filterPlaces(
  Iterable<GreenSpace> spaces, {
  String query = '',
  String? category,
}) {
  return [
    for (final s in spaces)
      if ((category == null || s.category == category) &&
          matchesPlaceQuery(s, query))
        s,
  ];
}

/// The categories present in [spaces], in a fixed friendly order (known
/// ones first, then any others alphabetically). Used for the filter chips,
/// so a chip never leads to an empty list.
List<String> placeCategories(Iterable<GreenSpace> spaces) {
  const known = ['park', 'garden', 'mangrove', 'trail', 'beach'];
  final present = {
    for (final s in spaces)
      if (s.category != null && s.category!.trim().isNotEmpty) s.category!,
  };
  final others = present.where((c) => !known.contains(c)).toList()..sort();
  return [
    for (final c in known)
      if (present.contains(c)) c,
    ...others,
  ];
}

/// Chip label for a category: "park" -> "Parks", "beach" -> "Beaches".
String categoryPluralLabel(String category) {
  if (category.isEmpty) return 'Other';
  final word = category[0].toUpperCase() + category.substring(1);
  if (word.endsWith('s')) return word;
  if (word.endsWith('ch') || word.endsWith('sh') || word.endsWith('x')) {
    return '${word}es';
  }
  return '${word}s';
}

/// Rough walking time for [meters] at an easy 80 m per minute (4.8 km/h),
/// at least one minute.
int walkMinutes(double meters) {
  final minutes = (meters / 80).round();
  return minutes < 1 ? 1 : minutes;
}
