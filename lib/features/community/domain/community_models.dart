import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../map/domain/green_space.dart';
import 'user_place.dart';

class PostAuthor {
  const PostAuthor({required this.id, required this.name, this.avatarUrl});

  final String id;
  final String name;
  final String? avatarUrl;

  factory PostAuthor.fromJson(Map<String, dynamic> j) {
    return PostAuthor(
      id: _str(j, 'id'),
      name: _displayName(j['name']),
      avatarUrl: j['avatar_url'] as String?,
    );
  }
}

class Liker {
  const Liker({required this.name, this.avatarUrl, this.userId});

  final String name;
  final String? avatarUrl;

  /// Who this is, when the server sends it (`id` or `user_id`). Lets an
  /// unlike take the right avatar off the post at once.
  final String? userId;

  factory Liker.fromJson(Map<String, dynamic> j) {
    return Liker(
      name: _displayName(j['name'], 'Someone'),
      avatarUrl: j['avatar_url'] as String?,
      userId: (j['id'] ?? j['user_id']) as String?,
    );
  }
}

class FeedPost {
  const FeedPost({
    required this.id,
    required this.createdAt,
    required this.author,
    required this.placeId,
    required this.placeName,
    required this.photoPaths,
    required this.likeCount,
    required this.commentCount,
    required this.likedByMe,
    required this.likers,
    this.caption,
    this.placeAddress,
    this.placeScore,
    this.quietLevel,
    this.run,
    this.visitMinutes,
    this.stressReduction,
    this.sharedPostId,
    this.sharedPlaceId,
    this.sharedPost,
    this.sharedPlace,
    this.userPlace,
  });

  final String id;
  final String? caption;
  final DateTime createdAt;
  final PostAuthor author;
  final String placeId;
  final String placeName;
  final String? placeAddress;

  /// The place's average quiet score. No longer shown on posts: a post
  /// shows [quietLevel], the poster's own rating from that visit.
  final double? placeScore;

  /// 1-5, what the poster rated the place's quiet on the visit in this
  /// post. Null when the post has no visit.
  final int? quietLevel;

  /// The run in this post, if it is a run post.
  final PostRun? run;

  /// False when the post is not tagged with one of EcoWell's green spaces
  /// (a run without one, or a post with a typed place or no place).
  bool get hasPlace => placeId.isNotEmpty;

  /// A place name to show: a green space or a typed place (not a run's
  /// title).
  bool get showsPlaceName =>
      hasPlace || (run == null && placeName.trim().isNotEmpty);

  /// Paths inside the "post-media" storage bucket.
  final List<String> photoPaths;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
  final List<Liker> likers;

  /// Copied from the poster's visit when they chose to include it.
  final int? visitMinutes;
  final int? stressReduction;

  final String? sharedPostId;
  final String? sharedPlaceId;
  final FeedPost? sharedPost;
  final GreenSpace? sharedPlace;

  /// A place people added themselves, with a pin (not a green space).
  final UserPlace? userPlace;

  bool get hasVisitStats => visitMinutes != null || stressReduction != null;

  bool get isShare => sharedPostId != null || sharedPlaceId != null;

  bool get isShareUnavailable =>
      (sharedPostId != null && sharedPost == null) ||
      (sharedPlaceId != null && sharedPlace == null);

  FeedPost copyWith({
    int? likeCount,
    int? commentCount,
    bool? likedByMe,
    List<Liker>? likers,
  }) {
    return FeedPost(
      id: id,
      createdAt: createdAt,
      author: author,
      placeId: placeId,
      placeName: placeName,
      photoPaths: photoPaths,
      likeCount: likeCount ?? this.likeCount,
      commentCount: commentCount ?? this.commentCount,
      likedByMe: likedByMe ?? this.likedByMe,
      likers: likers ?? this.likers,
      caption: caption,
      placeAddress: placeAddress,
      placeScore: placeScore,
      quietLevel: quietLevel,
      run: run,
      visitMinutes: visitMinutes,
      stressReduction: stressReduction,
      sharedPostId: sharedPostId,
      sharedPlaceId: sharedPlaceId,
      sharedPost: sharedPost,
      sharedPlace: sharedPlace,
      userPlace: userPlace,
    );
  }

  factory FeedPost.fromJson(Map<String, dynamic> j) {
    final run = j['run'] is Map
        ? PostRun.fromJson(Map<String, dynamic>.from(j['run'] as Map))
        : null;
    return FeedPost(
      id: j['id'] as String,
      caption: j['caption'] as String?,
      createdAt: _localTime(j, 'created_at'),
      author: PostAuthor.fromJson(
        Map<String, dynamic>.from(j['author'] as Map),
      ),
      placeId: _str(j, 'place_id'),
      // The green space's name, or a typed place name (the server sends
      // either as place_name). A run post without a place is named after
      // the run; a photo post without a place has no name.
      placeName: (j['place_name'] as String?) ?? run?.title ?? '',
      placeAddress: j['place_address'] as String?,
      placeScore: (j['place_score'] as num?)?.toDouble(),
      quietLevel: _intOrNull(j, 'quiet_level'),
      run: run,
      photoPaths: [
        for (final p in (j['photos'] as List<dynamic>? ?? const []))
          p as String,
      ],
      likeCount: _int(j, 'like_count'),
      commentCount: _int(j, 'comment_count'),
      likedByMe: (j['liked_by_me'] as bool?) ?? false,
      likers: [
        for (final l in (j['likers'] as List<dynamic>? ?? const []))
          Liker.fromJson(Map<String, dynamic>.from(l as Map)),
      ],
      visitMinutes: _intOrNull(j, 'visit_minutes'),
      stressReduction: _intOrNull(j, 'stress_reduction'),
      sharedPostId: j['shared_post_id'] as String?,
      sharedPlaceId: j['shared_place_id'] as String?,
      sharedPost: j['shared_post'] is Map
          ? FeedPost.fromJson(
              Map<String, dynamic>.from(j['shared_post'] as Map),
            )
          : null,
      sharedPlace: j['shared_place'] is Map
          ? GreenSpace.fromJson(
              Map<String, dynamic>.from(j['shared_place'] as Map),
            )
          : null,
      userPlace: UserPlace.tryParse(j['user_place']),
    );
  }
}

/// The run copied into a post: its numbers and its (privacy-trimmed) route.
class PostRun {
  const PostRun({
    required this.isRun,
    required this.title,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.route,
  });

  /// True for a run, false for a walk.
  final bool isRun;
  final String title;
  final double distanceMeters;
  final int durationSeconds;
  final List<LatLng> route;

  /// Seconds per kilometre, or null for a very short distance.
  int? get paceSecondsPerKm => distanceMeters < 10 || durationSeconds <= 0
      ? null
      : (durationSeconds / (distanceMeters / 1000)).round();

  factory PostRun.fromJson(Map<String, dynamic> j) {
    final isRun = j['type'] != 'walk';
    final title = (j['title'] as String?)?.trim() ?? '';
    return PostRun(
      isRun: isRun,
      title: title.isEmpty ? (isRun ? 'Run' : 'Walk') : title,
      distanceMeters: (j['distance_m'] as num?)?.toDouble() ?? 0,
      durationSeconds: (j['duration_s'] as num?)?.toInt() ?? 0,
      route: [
        for (final p in (j['route'] as List<dynamic>? ?? const []))
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
            LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
    );
  }
}

class PostComment {
  const PostComment({
    required this.id,
    required this.userId,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.authorAvatar,
    this.likeCount = 0,
    this.likedByMe = false,
    this.parentId,
  });

  final String id;
  final String userId;
  final String authorName;

  /// The top-level comment this one replies to; null for a top-level
  /// comment. Replies to a reply hang under the same top-level comment.
  final String? parentId;
  bool get isReply => parentId != null;
  final String? authorAvatar;
  final String body;
  final DateTime createdAt;

  /// Hearts on this comment (0 until `supabase/explore.sql` is applied).
  final int likeCount;
  final bool likedByMe;

  PostComment copyWith({int? likeCount, bool? likedByMe, String? parentId}) =>
      PostComment(
        id: id,
        userId: userId,
        authorName: authorName,
        authorAvatar: authorAvatar,
        body: body,
        createdAt: createdAt,
        likeCount: likeCount ?? this.likeCount,
        likedByMe: likedByMe ?? this.likedByMe,
        parentId: parentId ?? this.parentId,
      );

  factory PostComment.fromJson(Map<String, dynamic> j) {
    return PostComment(
      id: j['id'] as String,
      userId: _str(j, 'user_id'),
      authorName: _displayName(j['author_name']),
      authorAvatar: j['author_avatar'] as String?,
      body: _str(j, 'body'),
      createdAt: _localTime(j, 'created_at'),
      likeCount: _int(j, 'like_count'),
      likedByMe: (j['liked_by_me'] as bool?) ?? false,
      parentId: j['parent_id'] as String?,
    );
  }
}

/// A green space in "Trending green spaces this week" (get_trending_places):
/// only totals, never who visited.
class TrendingPlace {
  const TrendingPlace({
    required this.space,
    required this.visitCount,
    required this.visitorCount,
    this.avgReduction,
  });

  final GreenSpace space;

  /// Completed visits in the period.
  final int visitCount;

  /// Different people behind those visits.
  final int visitorCount;

  /// Average Stress Reduction Score (PSS-4 before minus after), or null
  /// when no visit has both check-ins.
  final double? avgReduction;

  static TrendingPlace? fromJson(Map<String, dynamic> j) {
    final place = j['place'];
    if (place is! Map) return null;
    try {
      return TrendingPlace(
        space: GreenSpace.fromJson(Map<String, dynamic>.from(place)),
        visitCount: _int(j, 'visit_count'),
        visitorCount: _int(j, 'visitor_count'),
        avgReduction: (j['avg_reduction'] as num?)?.toDouble(),
      );
    } catch (_) {
      // A place with a broken row is left out instead of hiding the list.
      return null;
    }
  }
}

/// Hearts on a green space (from get_place_social). Places have reviews
/// instead of comments; comments are only on posts.
class PlaceSocial {
  const PlaceSocial({
    required this.placeId,
    required this.likeCount,
    required this.likedByMe,
  });

  /// No likes yet (or not loaded).
  const PlaceSocial.none(this.placeId) : likeCount = 0, likedByMe = false;

  final String placeId;
  final int likeCount;
  final bool likedByMe;

  PlaceSocial copyWith({int? likeCount, bool? likedByMe}) {
    return PlaceSocial(
      placeId: placeId,
      likeCount: likeCount ?? this.likeCount,
      likedByMe: likedByMe ?? this.likedByMe,
    );
  }

  Map<String, dynamic> toJson() => {
    'place_id': placeId,
    'like_count': likeCount,
    'liked_by_me': likedByMe,
  };

  factory PlaceSocial.fromJson(Map<String, dynamic> j) {
    return PlaceSocial(
      placeId: j['place_id'] as String,
      likeCount: _int(j, 'like_count'),
      likedByMe: (j['liked_by_me'] as bool?) ?? false,
    );
  }
}

/// One person in a post's "Liked by" list (get_post_likers).
class PostLiker {
  const PostLiker({
    required this.id,
    required this.name,
    required this.likedAt,
    this.avatarUrl,
    this.following = false,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final DateTime likedAt;

  /// The signed-in user follows this person.
  final bool following;

  PostLiker copyWith({bool? following}) => PostLiker(
    id: id,
    name: name,
    avatarUrl: avatarUrl,
    likedAt: likedAt,
    following: following ?? this.following,
  );

  factory PostLiker.fromJson(Map<String, dynamic> j) {
    return PostLiker(
      id: _str(j, 'id'),
      name: _displayName(j['name']),
      avatarUrl: j['avatar_url'] as String?,
      likedAt: _localTime(j, 'liked_at'),
      following: (j['following'] as bool?) ?? false,
    );
  }
}

/// Someone the signed-in user follows (from get_following_profiles).
class FollowedUser {
  const FollowedUser({required this.id, required this.name, this.avatarUrl});

  final String id;
  final String name;
  final String? avatarUrl;

  factory FollowedUser.fromJson(Map<String, dynamic> j) {
    return FollowedUser(
      id: (j['user_id'] as String?) ?? _str(j, 'id'),
      name: _displayName(j['full_name']),
      avatarUrl: j['avatar_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'user_id': id,
    'full_name': name,
    'avatar_url': avatarUrl,
  };
}

class FollowChange {
  const FollowChange({required this.userId, required this.following});

  final String userId;
  final bool following;
}

class SuggestedUser {
  const SuggestedUser({
    required this.id,
    required this.name,
    required this.followers,
    this.avatarUrl,
    this.following = false,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final int followers;
  final bool following;

  SuggestedUser copyWith({bool? following, int? followers}) => SuggestedUser(
    id: id,
    name: name,
    avatarUrl: avatarUrl,
    followers: followers ?? this.followers,
    following: following ?? this.following,
  );

  factory SuggestedUser.fromJson(Map<String, dynamic> j) {
    return SuggestedUser(
      id: j['id'] as String,
      name: _displayName(j['name']),
      avatarUrl: j['avatar_url'] as String?,
      followers: _int(j, 'followers'),
    );
  }
}

/// The poster's latest finished visit at a place (offered when posting).
class VisitStats {
  const VisitStats({
    required this.visitId,
    required this.minutes,
    required this.reduction,
  });

  final String visitId;
  final int minutes;
  final int reduction;
}

/// One My Day photo (lasts 24 hours, shown only in the story row).
class MyDayItem {
  const MyDayItem({
    required this.id,
    required this.userId,
    required this.authorName,
    required this.photoPath,
    required this.createdAt,
    required this.expiresAt,
    required this.viewedByMe,
    required this.viewCount,
    this.authorAvatar,
    this.caption,
    this.visitMinutes,
    this.stressReduction,
    this.placeName,
  });

  final String id;
  final String userId;
  final String authorName;
  final String? authorAvatar;

  /// Path inside the "post-media" storage bucket.
  final String photoPath;
  final String? caption;

  /// A green space or typed place; null when the story has no place.
  final String? placeName;
  final int? visitMinutes;
  final int? stressReduction;
  final DateTime createdAt;
  final DateTime expiresAt;
  final bool viewedByMe;

  /// Only filled in for your own My Days.
  final int viewCount;

  factory MyDayItem.fromJson(Map<String, dynamic> j) {
    return MyDayItem(
      id: j['id'] as String,
      userId: _str(j, 'user_id'),
      authorName: _displayName(j['author_name']),
      authorAvatar: j['author_avatar'] as String?,
      photoPath: j['photo_path'] as String,
      caption: j['caption'] as String?,
      placeName: switch ((j['place_name'] as String?)?.trim()) {
        final String name when name.isNotEmpty => name,
        _ => null,
      },
      visitMinutes: _intOrNull(j, 'visit_minutes'),
      stressReduction: _intOrNull(j, 'stress_reduction'),
      createdAt: _localTime(j, 'created_at'),
      expiresAt: _localTime(j, 'expires_at'),
      viewedByMe: (j['viewed_by_me'] as bool?) ?? false,
      viewCount: _int(j, 'view_count'),
    );
  }
}

/// All active My Day photos of one person, oldest first.
class MyDayStory {
  const MyDayStory({
    required this.userId,
    required this.name,
    required this.items,
    this.avatarUrl,
  });

  final String userId;
  final String name;
  final String? avatarUrl;
  final List<MyDayItem> items;

  bool get hasUnseen => items.any((i) => !i.viewedByMe);
  DateTime get latest => items.last.createdAt;
}

// ---- JSON helpers shared by the models above ------------------------------

/// A display name, or [fallback] when the value is missing or blank.
String _displayName(Object? value, [String fallback = 'EcoWell user']) {
  final name = value is String ? value.trim() : '';
  return name.isEmpty ? fallback : name;
}

String _str(Map<String, dynamic> j, String key) => (j[key] as String?) ?? '';

int _int(Map<String, dynamic> j, String key) => (j[key] as num?)?.toInt() ?? 0;

int? _intOrNull(Map<String, dynamic> j, String key) =>
    (j[key] as num?)?.toInt();

DateTime _localTime(Map<String, dynamic> j, String key) =>
    DateTime.parse(j[key] as String).toLocal();
