import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/place_review.dart';

/// Place reviews (`supabase/place_reviews.sql`). The place page reads the
/// summary and newest reviews, cached so they still show offline. A review
/// written without a connection is queued and sent by [flushPending] once its
/// visit has reached the server.
class ReviewRepository {
  ReviewRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  static const _timeout = Duration(seconds: 8);

  /// Queued reviews older than this are dropped (their visit never synced).
  static const _pendingMaxAge = Duration(days: 14);

  String get _uid => _client.auth.currentUser?.id ?? '';

  // ---- reading ----------------------------------------------------------------

  Future<ReviewSummary> fetchSummary(String placeId) async {
    final res = await _client
        .rpc('get_place_review_summary', params: {'p_place_id': placeId})
        .timeout(_timeout);
    await _cacheQuietly(CacheKeys.placeReviewSummary(_uid, placeId), res);
    return ReviewSummary.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<ReviewSummary?> readCachedSummary(String placeId) async {
    final raw = await _cache.read(CacheKeys.placeReviewSummary(_uid, placeId));
    return raw is Map
        ? ReviewSummary.fromJson(Map<String, dynamic>.from(raw))
        : null;
  }

  /// Newest first. [before] is the `updatedAt` of the last review shown.
  Future<List<PlaceReview>> fetchReviews(
    String placeId, {
    int limit = 20,
    DateTime? before,
  }) async {
    final res = await _client
        .rpc(
          'get_place_reviews',
          params: {
            'p_place_id': placeId,
            'p_limit': limit,
            'p_before': before?.toUtc().toIso8601String(),
          },
        )
        .timeout(_timeout);
    if (before == null) {
      await _cacheQuietly(CacheKeys.placeReviews(placeId), res);
    }
    return _parseReviews(res);
  }

  Future<List<PlaceReview>?> readCachedReviews(String placeId) async {
    final raw = await _cache.read(CacheKeys.placeReviews(placeId));
    return raw is List ? _parseReviews(raw) : null;
  }

  /// The signed-in user's review of this place, or null.
  Future<PlaceReview?> fetchMyReview(String placeId) async {
    final row = await _client
        .from('place_reviews')
        .select(
          'id, place_id, user_id, rating, quiet_level, tags, body, '
          'created_at, updated_at',
        )
        .eq('place_id', placeId)
        .eq('user_id', _uid)
        .maybeSingle()
        .timeout(_timeout);
    return row == null ? null : PlaceReview.fromJson(row);
  }

  List<PlaceReview> _parseReviews(Object? rows) => [
    for (final r in (rows as List<dynamic>? ?? const []))
      if (r is Map) PlaceReview.fromJson(Map<String, dynamic>.from(r)),
  ];

  // ---- writing ----------------------------------------------------------------

  /// Posts or replaces the user's one review of this place. The database only
  /// accepts it from someone with a completed visit there.
  Future<void> save(
    String placeId,
    ReviewInput input, {
    String? visitId,
  }) async {
    final body = input.body?.trim();
    await _client
        .from('place_reviews')
        .upsert({
          'place_id': placeId,
          'user_id': _uid,
          'visit_id': ?visitId,
          'rating': input.rating,
          'quiet_level': input.quietLevel,
          'tags': input.tags,
          'body': body == null || body.isEmpty ? null : body,
        }, onConflict: 'place_id,user_id')
        .timeout(_timeout);
  }

  /// Keeps a review on the phone until [flushPending] can send it.
  /// A newer review of the same place replaces the queued one.
  Future<void> queue(String placeId, ReviewInput input) async {
    final pending = await _readPending();
    pending.removeWhere((p) => p['place_id'] == placeId);
    pending.add({
      'place_id': placeId,
      'queued_at': DateTime.now().toUtc().toIso8601String(),
      'review': input.toJson(),
    });
    await _cache.write(CacheKeys.pendingReviews(_uid), pending);
  }

  /// Sends queued reviews. Ones that still fail (the visit is not on the
  /// server yet) stay queued. Returns true when at least one was sent.
  Future<bool> flushPending() async {
    if (_uid.isEmpty) return false;
    final pending = await _readPending();
    if (pending.isEmpty) return false;

    final keep = <Map<String, dynamic>>[];
    var sent = false;
    for (final p in pending) {
      final queuedAt = DateTime.tryParse('${p['queued_at']}');
      if (queuedAt != null &&
          DateTime.now().toUtc().difference(queuedAt) > _pendingMaxAge) {
        continue;
      }
      try {
        await save(
          p['place_id'] as String,
          ReviewInput.fromJson(Map<String, dynamic>.from(p['review'] as Map)),
        );
        sent = true;
      } catch (e) {
        logDebug('Queued review not sent yet: $e');
        keep.add(p);
      }
    }
    await _cache.write(CacheKeys.pendingReviews(_uid), keep);
    return sent;
  }

  Future<List<Map<String, dynamic>>> _readPending() async {
    final raw = await _cache.read(CacheKeys.pendingReviews(_uid));
    return [
      if (raw is List)
        for (final p in raw)
          if (p is Map) Map<String, dynamic>.from(p),
    ];
  }

  Future<void> _cacheQuietly(String key, Object? json) async {
    try {
      await _cache.write(key, json);
    } catch (e) {
      logDebug('Could not cache "$key": $e');
    }
  }
}

final reviewRepositoryProvider = Provider<ReviewRepository>(
  (ref) =>
      ReviewRepository(Supabase.instance.client, ref.watch(jsonCacheProvider)),
);
