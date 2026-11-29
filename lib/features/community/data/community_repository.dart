import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/community_models.dart';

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
  Future<void> createPost({
    required String placeId,
    required String caption,
    required List<XFile> photos,
    String? visitId,
  }) async {
    final uid = currentUserId;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final uploaded = <String>[];
    try {
      for (var i = 0; i < photos.length; i++) {
        final isPng = photos[i].name.toLowerCase().endsWith('.png');
        final path = '$uid/${stamp}_$i.${isPng ? 'png' : 'jpg'}';
        final bytes = await photos[i].readAsBytes();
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
      await _client.rpc(
        'create_post',
        params: {
          'p_place_id': placeId,
          'p_caption': caption,
          'p_photo_paths': uploaded,
          'p_visit_id': visitId,
        },
      );
    } catch (e) {
      if (uploaded.isNotEmpty) {
        try {
          await _client.storage.from(_bucket).remove(uploaded);
        } catch (cleanupError) {
          // Best effort; the original error below is what the user sees.
          logDebug('Could not remove uploaded photos: $cleanupError');
        }
      }
      rethrow;
    }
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
    return [
      for (final r in (res as List<dynamic>))
        PostComment.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }

  Future<void> addComment(String postId, String body) async {
    await _client.from('post_comments').insert({
      'post_id': postId,
      'user_id': currentUserId,
      'body': body.trim(),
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

  // ---- place likes and comments ---------------------------------------------

  /// Like / comment counts per place (keyed by place id). One RPC call for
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
          commentCount: counts[id]?.commentCount ?? user[id]?.commentCount ?? 0,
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

  Future<List<PlaceComment>> fetchPlaceComments(String placeId) async {
    final res = await _client
        .from('place_comments')
        .select('id, user_id, body, created_at')
        .eq('place_id', placeId)
        .order('created_at', ascending: true);
    final rows = [
      for (final row in (res as List<dynamic>))
        Map<String, dynamic>.from(row as Map),
    ];
    if (rows.isEmpty) return const [];

    final userIds = rows
        .map((row) => row['user_id'] as String?)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final authors = <String, Map<String, dynamic>>{};
    if (userIds.isNotEmpty) {
      final profiles = await _client
          .from('public_profiles')
          .select('id, full_name, avatar_url')
          .inFilter('id', userIds);
      for (final profile in (profiles as List<dynamic>)) {
        final author = Map<String, dynamic>.from(profile as Map);
        authors[author['id'] as String] = {
          'full_name': author['full_name'],
          'avatar_url': author['avatar_url'],
        };
      }
    }

    return [
      for (final row in rows)
        PlaceComment.fromJson({...row, 'author': authors[row['user_id']]}),
    ];
  }

  Future<void> addPlaceComment(String placeId, String body) async {
    await _client.from('place_comments').insert({
      'place_id': placeId,
      'user_id': currentUserId,
      'body': body.trim(),
    });
  }

  Future<void> deletePlaceComment(String commentId) async {
    await _client.from('place_comments').delete().eq('id', commentId);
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

  /// Uploads the photo, then saves the My Day. Removes the photo again if
  /// saving fails.
  Future<void> createMyDay({
    required String placeId,
    required String placeName,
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
          await photo.readAsBytes(),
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
