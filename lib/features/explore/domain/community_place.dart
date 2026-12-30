import '../../community/domain/place_rating.dart';

/// A place that is not a registered green space, recommended because enough
/// different users posted there and most found it calming
/// (supabase/community_places.sql decides which places are sent).
class CommunityPlace {
  const CommunityPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.userCount,
    required this.counts,
    required this.photoPath,
    this.address,
    this.quietAvg,
    this.quietCount = 0,
    this.photoPostId,
    this.photoBy,
  });

  final String id;
  final String name;
  final String? address;
  final double lat;
  final double lng;

  /// Different users who posted a photo here and rated the place.
  final int userCount;

  /// How many of them gave each answer.
  final Map<CalmAnswer, int> counts;

  /// Average quiet level (1 to 5), null when nobody answered it.
  final double? quietAvg;
  final int quietCount;

  /// A photo a user posted here (path in the post-media bucket), the post
  /// it belongs to and who posted it.
  final String photoPath;
  final String? photoPostId;
  final String? photoBy;

  int countOf(CalmAnswer a) => counts[a] ?? 0;

  /// "Very calming" and "Calming" together (top-two-box).
  int get calmingCount =>
      countOf(CalmAnswer.veryCalming) + countOf(CalmAnswer.calming);

  /// "4 of 5"
  String get calmingShare => '$calmingCount of $userCount';

  String get peopleText => userCount == 1
      ? '1 person shared photos'
      : '$userCount people shared photos';

  /// Null for a row that cannot be shown (left out of the list).
  static CommunityPlace? tryParse(Object? row) {
    if (row is! Map) return null;
    final id = row['id'];
    final lat = row['lat'];
    final lng = row['lng'];
    final photo = row['photo_path'];
    if (id is! String || lat is! num || lng is! num || photo is! String) {
      return null;
    }
    String? text(String key) {
      final t = row[key]?.toString().trim() ?? '';
      return t.isEmpty ? null : t;
    }

    int count(String key) => switch (row[key]) {
      final num n => n.toInt(),
      _ => 0,
    };
    return CommunityPlace(
      id: id,
      name: text('name') ?? 'Photo location',
      address: text('address'),
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      userCount: count('user_count'),
      counts: {for (final a in CalmAnswer.values) a: count(a.key)},
      quietAvg: switch (row['quiet_avg']) {
        final num n => n.toDouble(),
        _ => null,
      },
      quietCount: count('quiet_count'),
      photoPath: photo,
      photoPostId: text('photo_post_id'),
      photoBy: text('photo_by'),
    );
  }

  static List<CommunityPlace> parseList(Object? rows) => [
    if (rows is List)
      for (final r in rows) ?tryParse(r),
  ];
}

/// Why a user reports a community place. The keys are what the database
/// stores.
enum PlaceReportReason {
  private('private', 'It is private property or a home'),
  notNature('not_nature', 'It is not a nature or green spot'),
  unsafe('unsafe', 'It is unsafe'),
  wrongLocation('wrong_location', 'The location is wrong');

  const PlaceReportReason(this.key, this.label);

  final String key;
  final String label;
}
