import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/community_models.dart';
import '../domain/place_rating.dart';
import '../domain/post_attachment.dart';
import '../domain/user_place.dart';

class CommunityRepository {
  CommunityRepository(this._client, this._cache);
  final SupabaseClient _client;
  final JsonCache _cache;

  static const _bucket = 'post-media';
  final _followChanges = StreamController<FollowChange>.broadcast();

  String get currentUserId => _client.auth.currentUser?.id ?? '';
  Stream<FollowChange> get followChanges => _followChanges.stream;

  /// Public link of a photo stored in the post-media bucket.
  static String photoUrl(String path) =>
      Supabase.instance.client.storage.from(_bucket).getPublicUrl(path);

  // ---- feed ----------------------------------------------------------------

  /// The first page of the feed is also kept on the phone, so Explore can
  /// show the last posts the user saw without a connection.
  Future<List<FeedPost>> fetchFeed({
    DateTime? before,
    bool followingOnly = false,
    int limit = 20,
  }) async {
    final firstPage = before == null;
    final cacheKey = followingOnly
        ? CacheKeys.feedFollowing
        : CacheKeys.feedAll;
    try {
      final res = await _client
          .rpc(
            'get_feed',
            params: {
              'p_limit': limit,
              'p_before': before?.toUtc().toIso8601String(),
              'p_following_only': followingOnly,
            },
          )
          .timeout(const Duration(seconds: 8));
      if (firstPage) await _cache.write(cacheKey, res);
      return _parseFeed(res);
    } catch (e) {
      if (!firstPage) rethrow;
      logDebug('Feed fetch failed, trying cache: $e');
      final cached = await _cache.read(cacheKey);
      if (cached is List) return _parseFeed(cached);
      rethrow;
    }
  }

  List<FeedPost> _parseFeed(Object? rows) => [
    for (final r in (rows as List<dynamic>))
      FeedPost.fromJson(Map<String, dynamic>.from(r as Map)),
  ];

  Future<FeedPost> fetchPost(String postId) async {
    final res = await _client.rpc('get_post', params: {'p_id': postId});
    if (res == null) throw StateError('Post not found');
    return FeedPost.fromJson(Map<String, dynamic>.from(res as Map));
  }

  // ---- posting ---------------------------------------------------------------

  /// Uploads the photos, then saves the post. If saving fails, the uploaded
  /// photos are removed again.
  ///
  /// The place is optional: [placeId] for one of EcoWell's green spaces, or
  /// [placeLabel] for a typed place EcoWell does not list
  /// (supabase/optional_place.sql), or neither.
  Future<void> createPost({
    String? placeId,
    String? placeLabel,
    String? userPlaceId,
    required String caption,
    required List<XFile> photos,
    String? visitId,
  }) async {
    final uploaded = <String>[];
    try {
      uploaded.addAll(await _uploadPhotos(photos));
      await _client.rpc(
        'create_post',
        params: {
          'p_place_id': placeId,
          'p_caption': caption,
          'p_photo_paths': uploaded,
          'p_visit_id': visitId,
          // Only sent when used, so plain posts also work before
          // optional_place.sql has been run.
          if (placeId == null && userPlaceId != null)
            'p_user_place_id': userPlaceId
          else if (placeId == null && placeLabel != null)
            'p_place_label': placeLabel,
        },
      );
    } catch (e) {
      await _removeUploads(uploaded);
      rethrow;
    }
  }

  /// A photo post at a place that is not a registered green space, with the
  /// user's rating of it. Both are saved together or not at all
  /// (supabase/community_places.sql).
  Future<void> createRatedPost({
    required String userPlaceId,
    required PlaceRatingDraft rating,
    required String caption,
    required List<XFile> photos,
  }) async {
    final uploaded = <String>[];
    try {
      uploaded.addAll(await _uploadPhotos(photos));
      await _client.rpc(
        'create_rated_post',
        params: {
          'p_user_place_id': userPlaceId,
          'p_caption': caption,
          'p_photo_paths': uploaded,
          ...rating.toParams(),
        },
      );
    } catch (e) {
      await _removeUploads(uploaded);
      rethrow;
    }
  }

  /// A run post (supabase/activity_posts.sql). The run must already be on
  /// the server. [route] is what the post shows, already trimmed when the
  /// user hides the start and finish. Photos and [placeId] are optional.
  Future<void> createRunPost({
    required String runId,
    required String title,
    required List<LatLng> route,
    required String caption,
    required List<XFile> photos,
    String? placeId,
  }) async {
    final uploaded = <String>[];
    try {
      uploaded.addAll(await _uploadPhotos(photos));
      await _client.rpc(
        'create_run_post',
        params: {
          'p_run_id': runId,
          'p_caption': caption,
          'p_photo_paths': uploaded,
          'p_place_id': placeId,
          'p_title': title,
          'p_route': [
            for (final p in route)
              [
                double.parse(p.latitude.toStringAsFixed(6)),
                double.parse(p.longitude.toStringAsFixed(6)),
              ],
          ],
        },
      );
    } catch (e) {
      await _removeUploads(uploaded);
      rethrow;
    }
  }

  Future<List<String>> _uploadPhotos(List<XFile> photos) async {
    final uid = currentUserId;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final uploaded = <String>[];
    try {
      for (var i = 0; i < photos.length; i++) {
        final isPng = photos[i].name.toLowerCase().endsWith('.png');
        final path = '$uid/${stamp}_$i.${isPng ? 'png' : 'jpg'}';
        final bytes = await _photoForUpload(photos[i], isPng: isPng);
        await _client.storage
            .from(_bucket)
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(
                contentType: isPng ? 'image/png' : 'image/jpeg',
              ),
            );
        uploaded.add(path);
      }
    } catch (e) {
      await _removeUploads(uploaded);
      rethrow;
    }
    return uploaded;
  }

  /// The photo as it is uploaded: at most about 1600 px, turned upright,
  /// and with all its EXIF data removed, including the GPS location. The
  /// composer keeps the original photo so it can read the location first;
  /// only the post's place is shared, never the coordinates in the file.
  Future<Uint8List> _photoForUpload(XFile photo, {required bool isPng}) {
    return FlutterImageCompress.compressWithFile(
      photo.path,
      minWidth: 1600,
      minHeight: 1600,
      quality: isPng ? 95 : 80,
      format: isPng ? CompressFormat.png : CompressFormat.jpeg,
      keepExif: false,
    ).then((out) {
      // Never fall back to the original file: it may hold the location.
      if (out == null || out.isEmpty) {
        throw StateError('Could not prepare the photo for upload.');
      }
      return out;
    });
  }

  Future<void> _removeUploads(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _client.storage.from(_bucket).remove(paths);
    } catch (cleanupError) {
      // Best effort; the original error is what the user sees.
      logDebug('Could not remove uploaded photos: $cleanupError');
    }
  }

  /// A post about one finished visit (supabase/activity_posts.sql). The
  /// server takes the place, minutes and stress change from the visit.
  /// Photos are optional.
  Future<void> createVisitPost({
    required String visitId,
    required String caption,
    required List<XFile> photos,
  }) async {
    final uploaded = <String>[];
    try {
      uploaded.addAll(await _uploadPhotos(photos));
      await _client.rpc(
        'create_visit_post',
        params: {
          'p_visit_id': visitId,
          'p_caption': caption,
          'p_photo_paths': uploaded,
        },
      );
    } catch (e) {
      await _removeUploads(uploaded);
      rethrow;
    }
  }

  /// The signed-in user's last finished visits, newest first, for "Attach
  /// a recent activity" on the + composer.
  Future<List<VisitAttachment>> recentVisits({int limit = 5}) async {
    final uid = currentUserId;
    if (uid.isEmpty) return const [];
    final rows =
        await _client
                .from('visit_summaries')
                .select(
                  'visit_id, place_id, entry_time, exit_time, '
                  'stress_reduction_score',
                )
                .eq('user_id', uid)
                .eq('status', 'completed')
                .not('exit_time', 'is', null)
                .order('entry_time', ascending: false)
                .limit(limit)
            as List<dynamic>;
    return [
      for (final raw in rows)
        () {
          final r = Map<String, dynamic>.from(raw as Map);
          final entry = DateTime.parse(r['entry_time'] as String).toLocal();
          final exit = DateTime.parse(r['exit_time'] as String).toLocal();
          return VisitAttachment(
            visitId: r['visit_id'] as String,
            placeId: r['place_id'] as String,
            entryTime: entry,
            minutes: exit.difference(entry).inMinutes,
            reduction: (r['stress_reduction_score'] as num?)?.toInt() ?? 0,
          );
        }(),
    ];
  }

  Future<void> deletePost(FeedPost post) async {
    await _client.from('posts').delete().eq('id', post.id);
    try {
      await _client.storage.from(_bucket).remove(post.photoPaths);
    } catch (_) {
      // The post is gone; leftover files are not shown anywhere.
    }
  }

  Future<void> sharePostToFeed({
    required String postId,
    String caption = '',
  }) async {
    await _client.rpc(
      'share_post_to_feed',
      params: {'p_post_id': postId, 'p_caption': caption.trim()},
    );
  }

  Future<void> sharePlaceToFeed({
    required String placeId,
    String caption = '',
  }) async {
    await _client.rpc(
      'share_place_to_feed',
      params: {'p_place_id': placeId, 'p_caption': caption.trim()},
    );
  }

  Future<void> reportPost(String postId, String reason) async {
    await _client.from('post_reports').insert({
      'post_id': postId,
      'reporter_id': currentUserId,
      'reason': reason,
    });
  }

  /// The user's latest finished visit at this place, or null.
  Future<VisitStats?> latestVisitAt(String placeId) async {
    final rows =
        await _client
                .from('visit_summaries')
                .select(
                  'visit_id, entry_time, exit_time, stress_reduction_score',
                )
                .eq('place_id', placeId)
                .eq('status', 'completed')
                .order('entry_time', ascending: false)
                .limit(1)
            as List<dynamic>;
    if (rows.isEmpty) return null;
    final r = Map<String, dynamic>.from(rows.first as Map);
    final exit = r['exit_time'] as String?;
    if (exit == null) return null;
    final minutes = DateTime.parse(
      exit,
    ).difference(DateTime.parse(r['entry_time'] as String)).inMinutes;
    return VisitStats(
      visitId: r['visit_id'] as String,
      minutes: minutes,
      reduction: (r['stress_reduction_score'] as num?)?.toInt() ?? 0,
    );
  }

  // ---- likes and comments ------------------------------------------------------

  Future<void> setLike(String postId, bool like) async {
    if (like) {
      await _client
          .from('post_likes')
          .upsert(
            {'post_id': postId, 'user_id': currentUserId},
            onConflict: 'post_id,user_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('post_likes')
          .delete()
          .eq('post_id', postId)
          .eq('user_id', currentUserId);
    }
  }

  Future<List<PostComment>> fetchComments(String postId) async {
    final res = await _client.rpc(
      'get_comments',
      params: {'p_post_id': postId},
    );
    final comments = [
      for (final r in (res as List<dynamic>))
        PostComment.fromJson(Map<String, dynamic>.from(r as Map)),
    ];

    // Which comments are replies (needs supabase/comment_replies.sql). If
    // that is not applied yet, every comment simply shows as top-level.
    try {
      final rows = await _client.rpc(
        'get_comment_parents',
        params: {'p_post_id': postId},
      );
      final parents = <String, String>{
        for (final r in (rows as List<dynamic>))
          if ((r as Map)['parent_id'] != null)
            r['id'] as String: r['parent_id'] as String,
      };
      if (parents.isNotEmpty) {
        return [
          for (final c in comments)
            parents.containsKey(c.id)
                ? c.copyWith(parentId: parents[c.id])
                : c,
        ];
      }
    } catch (e) {
      logDebug('Comment replies unavailable: $e');
    }
    return comments;
  }

  /// Adds a comment. With [parentId] it is a reply to that top-level
  /// comment.
  Future<void> addComment(
    String postId,
    String body, {
    String? parentId,
  }) async {
    await _client.from('post_comments').insert({
      'post_id': postId,
      'user_id': currentUserId,
      'body': body.trim(),
      'parent_id': ?parentId,
    });
  }

  Future<void> deleteComment(String commentId) async {
    await _client.from('post_comments').delete().eq('id', commentId);
  }

  /// Everyone who liked [postId], newest first, one page at a time: pass
  /// the `likedAt` of the last person shown as [before] for the next page.
  Future<List<PostLiker>> fetchPostLikers(
    String postId, {
    DateTime? before,
    int limit = 30,
  }) async {
    final res = await _client.rpc(
      'get_post_likers',
      params: {
        'p_post_id': postId,
        'p_limit': limit,
        'p_before': before?.toUtc().toIso8601String(),
      },
    );
    return [
      for (final r in (res as List<dynamic>))
        PostLiker.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }

  /// Heart on a comment (needs `supabase/explore.sql`).
  Future<void> setCommentLike(String commentId, bool like) async {
    if (like) {
      await _client
          .from('post_comment_likes')
          .upsert(
            {'comment_id': commentId, 'user_id': currentUserId},
            onConflict: 'comment_id,user_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('post_comment_likes')
          .delete()
          .eq('comment_id', commentId)
          .eq('user_id', currentUserId);
    }
  }

  // ---- trending green spaces ----------------------------------------------------

  /// Green spaces with the most completed visits this week, for the row on
  /// Explore. Kept on the phone so the row still shows offline.
  Future<List<TrendingPlace>> fetchTrendingPlaces({
    int days = 7,
    int limit = 10,
  }) async {
    try {
      final res = await _client
          .rpc(
            'get_trending_places',
            params: {'p_days': days, 'p_limit': limit},
          )
          .timeout(const Duration(seconds: 8));
      await _cache.write(CacheKeys.trendingPlaces, res);
      return _parseTrending(res);
    } catch (e) {
      logDebug('Trending places failed, trying cache: $e');
      final cached = await _cache.read(CacheKeys.trendingPlaces);
      if (cached is List) return _parseTrending(cached);
      rethrow;
    }
  }

  List<TrendingPlace> _parseTrending(Object? rows) => [
    for (final r in (rows as List<dynamic>? ?? const []))
      if (r is Map) ?TrendingPlace.fromJson(Map<String, dynamic>.from(r)),
  ];

  // ---- place likes --------------------------------------------------------------

  /// Like counts per place (keyed by place id). One RPC call for
  /// the whole Home list. The latest successful response is cached per user
  /// so Home can show its last-known counts offline.
  Future<Map<String, PlaceSocial>> fetchPlaceSocial() async {
    try {
      final res = await _client
          .rpc('get_place_social')
          .timeout(const Duration(seconds: 8));
      final map = _parsePlaceSocial(res);
      try {
        await cachePlaceSocial(map);
      } catch (e) {
        logDebug('Could not cache place social data: $e');
      }
      return map;
    } catch (e) {
      logDebug('Place social fetch failed, trying cache: $e');
      final cached = await readCachedPlaceSocial();
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<Map<String, PlaceSocial>?> readCachedPlaceSocial() async {
    final cachedCounts = await _cache.read(CacheKeys.placeSocialCounts);
    final cachedUser = await _cache.read(CacheKeys.placeSocial(currentUserId));
    final counts = cachedCounts is List
        ? _parsePlaceSocial(cachedCounts)
        : <String, PlaceSocial>{};
    final user = cachedUser is List
        ? _parsePlaceSocial(cachedUser)
        : <String, PlaceSocial>{};

    if (counts.isEmpty && user.isEmpty) return null;

    return {
      for (final id in {...counts.keys, ...user.keys})
        id: PlaceSocial(
          placeId: id,
          likeCount: counts[id]?.likeCount ?? user[id]?.likeCount ?? 0,
          likedByMe: user[id]?.likedByMe ?? false,
        ),
    };
  }

  Future<void> cachePlaceSocial(Map<String, PlaceSocial> social) async {
    await _cache.write(CacheKeys.placeSocial(currentUserId), [
      for (final item in social.values) item.toJson(),
    ]);
    await _cache.write(CacheKeys.placeSocialCounts, [
      for (final item in social.values)
        item.copyWith(likedByMe: false).toJson(),
    ]);
  }

  Map<String, PlaceSocial> _parsePlaceSocial(Object? rows) {
    final map = <String, PlaceSocial>{};
    for (final row in rows as List<dynamic>) {
      final item = PlaceSocial.fromJson(Map<String, dynamic>.from(row as Map));
      map[item.placeId] = item;
    }
    return map;
  }

  Future<void> setPlaceLike(String placeId, bool like) async {
    if (like) {
      await _client
          .from('place_likes')
          .upsert(
            {'place_id': placeId, 'user_id': currentUserId},
            onConflict: 'place_id,user_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('place_likes')
          .delete()
          .eq('place_id', placeId)
          .eq('user_id', currentUserId);
    }
  }

  // ---- My Day ------------------------------------------------------------------

  /// Active My Days of you and the people you follow, grouped per person:
  /// yours first, then people with unseen photos, then the rest.
  Future<List<MyDayStory>> fetchMyDayStories() async {
    final res = await _client.rpc('get_my_day_items');
    final byUser = <String, List<MyDayItem>>{};
    for (final r in (res as List<dynamic>)) {
      final item = MyDayItem.fromJson(Map<String, dynamic>.from(r as Map));
      byUser.putIfAbsent(item.userId, () => []).add(item);
    }
    final stories = [
      for (final e in byUser.entries)
        MyDayStory(
          userId: e.key,
          name: e.value.first.authorName,
          avatarUrl: e.value.first.authorAvatar,
          items: e.value,
        ),
    ];
    final me = currentUserId;
    int rank(MyDayStory s) => s.userId == me ? 0 : (s.hasUnseen ? 1 : 2);
    stories.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : b.latest.compareTo(a.latest);
    });
    return stories;
  }

  /// User places near a point, nearest first (people's own places, like
  /// Facebook's custom places). Empty when none or when they cannot be
  /// loaded.
  Future<List<UserPlace>> nearbyUserPlaces(double lat, double lng) async {
    try {
      final rows = await _client.rpc(
        'nearby_user_places',
        params: {'p_lat': lat, 'p_lng': lng},
      );
      return [
        for (final row in rows as List)
          UserPlace.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
    } catch (e) {
      logDebug('Could not load user places: $e');
      return const [];
    }
  }

  /// Saves a place for everyone on EcoWell, or returns the one already
  /// saved for the same Google place (no duplicates).
  Future<UserPlace> saveUserPlace({
    required String name,
    required double lat,
    required double lng,
    String? googlePlaceId,
    String? address,
  }) async {
    final row = await _client.rpc(
      'save_user_place',
      params: {
        'p_name': name,
        'p_lat': lat,
        'p_lng': lng,
        'p_google_place_id': googlePlaceId,
        'p_address': address,
      },
    );
    return UserPlace.fromJson(Map<String, dynamic>.from(row as Map));
  }

  /// Google place search as the person types (place-search Edge Function;
  /// the Google key stays on the server). [sessionToken] groups one search
  /// with its [placeDetails] call for billing.
  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    double? lat,
    double? lng,
    required String sessionToken,
  }) async {
    final res = await _client.functions.invoke(
      'place-search',
      body: {
        'action': 'search',
        'query': query,
        'lat': ?lat,
        'lng': ?lng,
        'sessionToken': sessionToken,
      },
    );
    final data = res.data;
    if (data is! Map || data['suggestions'] is! List) return const [];
    return [
      for (final s in data['suggestions'] as List)
        if (s is Map && s['placeId'] is String)
          PlaceSuggestion.fromJson(Map<String, dynamic>.from(s)),
    ];
  }

  /// The chosen search result's name, address and location.
  Future<({String name, String address, double lat, double lng})>
  placeDetails(String placeId, {required String sessionToken}) async {
    final res = await _client.functions.invoke(
      'place-search',
      body: {
        'action': 'details',
        'placeId': placeId,
        'sessionToken': sessionToken,
      },
    );
    final d = Map<String, dynamic>.from(res.data as Map);
    return (
      name: (d['name'] as String?) ?? '',
      address: (d['address'] as String?) ?? '',
      lat: (d['lat'] as num).toDouble(),
      lng: (d['lng'] as num).toDouble(),
    );
  }

  /// Uploads the photo, then saves the My Day. Removes the photo again if
  /// saving fails.
  ///
  /// The place is optional: a green space ([placeId] and its name), a typed
  /// place ([placeName] only), or neither (supabase/optional_place.sql).
  Future<void> createMyDay({
    String? placeId,
    String? placeName,
    String? userPlaceId,
    required String caption,
    required XFile photo,
    int? visitMinutes,
    int? stressReduction,
  }) async {
    final isPng = photo.name.toLowerCase().endsWith('.png');
    final path =
        '$currentUserId/myday_'
        '${DateTime.now().millisecondsSinceEpoch}.${isPng ? 'png' : 'jpg'}';
    await _client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          await _photoForUpload(photo, isPng: isPng),
          fileOptions: FileOptions(
            contentType: isPng ? 'image/png' : 'image/jpeg',
          ),
        );
    try {
      final text = caption.trim();
      await _client.from('my_days').insert({
        'photo_path': path,
        'caption': text.isEmpty ? null : text,
        'place_id': placeId,
        'place_name': placeName,
        // Only sent when used (the column comes from optional_place.sql).
        'user_place_id': ?userPlaceId,
        'visit_minutes': visitMinutes,
        'stress_reduction': stressReduction,
      });
    } catch (e) {
      try {
        await _client.storage.from(_bucket).remove([path]);
      } catch (cleanupError) {
        // Best effort; the original error below is what the user sees.
        logDebug('Could not remove uploaded My Day photo: $cleanupError');
      }
      rethrow;
    }
  }

  Future<void> markMyDayViewed(String myDayId) async {
    await _client
        .from('my_day_views')
        .upsert(
          {'my_day_id': myDayId, 'viewer_id': currentUserId},
          onConflict: 'my_day_id,viewer_id',
          ignoreDuplicates: true,
        );
  }

  /// Hearts on My Day (supabase/notifications.sql). Returns the ids you
  /// hearted and, for your own My Days, how many hearts each has.
  Future<({Set<String> mine, Map<String, int> counts})> fetchMyDayHearts(
    List<String> ids,
  ) async {
    if (ids.isEmpty) return (mine: <String>{}, counts: <String, int>{});
    final rows = await _client
        .from('my_day_likes')
        .select('my_day_id, user_id')
        .inFilter('my_day_id', ids);
    final mine = <String>{};
    final counts = <String, int>{};
    for (final r in rows) {
      final id = '${r['my_day_id']}';
      if (r['user_id'] == currentUserId) mine.add(id);
      counts[id] = (counts[id] ?? 0) + 1;
    }
    return (mine: mine, counts: counts);
  }

  Future<void> setMyDayHeart(String myDayId, bool on) async {
    if (on) {
      await _client
          .from('my_day_likes')
          .upsert(
            {'my_day_id': myDayId, 'user_id': currentUserId},
            onConflict: 'my_day_id,user_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('my_day_likes')
          .delete()
          .eq('my_day_id', myDayId)
          .eq('user_id', currentUserId);
    }
  }

  Future<void> deleteMyDay(MyDayItem item) async {
    await _client.from('my_days').delete().eq('id', item.id);
    try {
      await _client.storage.from(_bucket).remove([item.photoPath]);
    } catch (_) {
      // The row is gone; a leftover file is not shown anywhere.
    }
  }

  // ---- people --------------------------------------------------------------------

  /// Everyone the signed-in user follows (display name + avatar).
  Future<List<FollowedUser>> fetchFollowing() async {
    final userId = currentUserId;
    if (userId.isEmpty) {
      throw StateError(
        'Cannot fetch followed profiles without a signed-in user.',
      );
    }

    final cacheKey = CacheKeys.followingProfiles(userId);
    try {
      final res = await _client
          .rpc('get_following_profiles')
          .timeout(const Duration(seconds: 8));
      final following = [
        for (final r in (res as List<dynamic>))
          FollowedUser.fromJson(Map<String, dynamic>.from(r as Map)),
      ];
      try {
        await _cache.write(cacheKey, [
          for (final user in following) user.toJson(),
        ]);
      } catch (e) {
        logDebug('Could not cache followed profiles: $e');
      }
      return following;
    } catch (e) {
      logDebug('Following fetch failed, trying cache: $e');
      try {
        final cached = await _cache.read(cacheKey);
        if (cached is List) {
          return [
            for (final r in cached)
              FollowedUser.fromJson(Map<String, dynamic>.from(r as Map)),
          ];
        }
      } catch (cacheError) {
        logDebug('Could not read followed profiles cache: $cacheError');
      }
      rethrow;
    }
  }

  /// One user's posts, in the same shape as the feed (profile screen).
  /// The first (only) page is cached per user, so a timeline that was
  /// loaded while online still shows without a connection.
  Future<List<FeedPost>> fetchUserPosts(String userId) async {
    final cacheKey = CacheKeys.userPosts(userId);
    try {
      final res = await _client
          .rpc('get_user_posts', params: {'p_user_id': userId})
          .timeout(const Duration(seconds: 8));
      await _cache.write(cacheKey, res);
      return _parseFeed(res);
    } catch (e) {
      logDebug('User posts fetch failed, trying cache: $e');
      final cached = await _cache.read(cacheKey);
      if (cached is List) return _parseFeed(cached);
      rethrow;
    }
  }

  Future<List<SuggestedUser>> fetchSuggested({int limit = 10}) async {
    final res = await _client.rpc(
      'get_suggested_users',
      params: {'p_limit': limit},
    );
    return [
      for (final r in (res as List<dynamic>))
        SuggestedUser.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }

  Future<void> setFollow(String userId, bool follow) async {
    if (follow) {
      await _client
          .from('follows')
          .upsert(
            {'follower_id': currentUserId, 'following_id': userId},
            onConflict: 'follower_id,following_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('follows')
          .delete()
          .eq('follower_id', currentUserId)
          .eq('following_id', userId);
    }
    _followChanges.add(FollowChange(userId: userId, following: follow));
  }

  void dispose() {
    _followChanges.close();
  }
}

final communityRepositoryProvider = Provider<CommunityRepository>((ref) {
  final repository = CommunityRepository(
    Supabase.instance.client,
    ref.watch(jsonCacheProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});
