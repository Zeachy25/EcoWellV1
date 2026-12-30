import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../logger.dart';
import 'local_cipher.dart';
import 'offline_database.dart';

/// Typed wrapper around the `cache_entries` table: JSON snapshots of server
/// responses together with the time they were saved.
///
/// Repositories write after a successful fetch and read when the network
/// call fails, which is what keeps the app usable without a connection.
class JsonCache {
  JsonCache(this._offline, [LocalCipher? cipher])
    : _cipher = cipher ?? LocalCipher.instance;
  final OfflineDatabase _offline;

  /// Snapshots hold personal data (profile, feed, chat), so they are
  /// encrypted on the phone (NFR-04).
  final LocalCipher _cipher;

  Future<void> write(String key, Object? json) async {
    final db = await _offline.database;
    await db.insert('cache_entries', {
      'key': key,
      'json': await _cipher.encrypt(jsonEncode(json)),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The cached value, or null when this key was never saved.
  Future<Object?> read(String key) async {
    final db = await _offline.database;
    final rows = await db.query(
      'cache_entries',
      columns: ['json'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      return jsonDecode(await _cipher.decrypt(rows.first['json'] as String));
    } catch (e) {
      // A damaged (or unreadable) entry behaves like a missing one; the next
      // fetch rewrites it.
      logDebug('Cache entry "$key" could not be read: $e');
      return null;
    }
  }

  /// Removes personal snapshots (profile, dashboard, feed, weather, cached
  /// profile pages and following lists) when the user signs out. Shared data
  /// such as green spaces stays.
  Future<void> clearPersonal() async {
    await _offline.clearCache(const [
      'profile',
      'dashboard',
      'weather',
      'feed_all',
      'feed_following',
    ]);
    await _offline.clearCacheByPrefix(const [
      'user_profile:',
      'user_posts:',
      'ai_chat:',
      'following_profiles:',
      'name_clip:',
      'place_review_summary:',
      'stress_checks:', // health data: "Check my stress" results
      'visit_habits:', // visit times and stress results
      'seen_posts:', // which feed posts were seen on this phone
      'visited_places:', // where the user finished visits
      'community_places:', // leaves out places this user reported
    ]);
  }
}

/// Cache keys used across features, so nothing is misspelled twice.
abstract final class CacheKeys {
  static const profile = 'profile';
  static const dashboard = 'dashboard';
  static const weather = 'weather';
  static const feedAll = 'feed_all';
  static const feedFollowing = 'feed_following';
  static const greenSpaces = 'green_spaces';

  /// Personal name clip info, per account.
  static String nameClip(String uid) => 'name_clip:$uid';

  /// Activities are cached per type ("breathing", "grounding").
  static String activities(String type) => 'activities:$type';

  /// Public profile header of one user (cached per id, offline profiles).
  static String userProfile(String uid) => 'user_profile:$uid';

  /// The first page of one user's posts (profile timeline, offline).
  static String userPosts(String uid) => 'user_posts:$uid';

  /// Green spaces where the user finished a visit (per account).
  static String visitedPlaces(String uid) => 'visited_places:$uid';

  /// Feed posts seen on this phone (per account), to put unseen first.
  static String seenPosts(String uid) => 'seen_posts:$uid';

  /// Recent visit start times and Stress Reduction Scores (per account),
  /// for the habit-based "best time outside" line.
  static String visitHabits(String uid) => 'visit_habits:$uid';

  /// People followed by the signed-in user (cached per account).
  static String followingProfiles(String uid) => 'following_profiles:$uid';

  /// Cached place social counts and the signed-in user's like state.
  static String placeSocial(String uid) => 'place_social:$uid';

  /// Public aggregate counts shared across accounts on this device.
  static const placeSocialCounts = 'place_social_counts';

  /// "Trending green spaces this week" (totals only, same for everyone).
  static const trendingPlaces = 'trending_places';
  static const recommendedPlaces = 'recommended_places';

  /// "Discovered by the community" (per account: places the user reported
  /// are left out).
  static String communityPlaces(String uid) => 'community_places:$uid';

  /// Review averages, counts and the user's own review of one place.
  static String placeReviewSummary(String uid, String placeId) =>
      'place_review_summary:$uid:$placeId';

  /// The newest reviews of one place (same for everyone).
  static String placeReviews(String placeId) => 'place_reviews:$placeId';

  /// Reviews written offline, waiting for their visit to reach the server.
  static String pendingReviews(String uid) => 'pending_reviews:$uid';

  /// The signed-in user's AI coach conversation.
  static String aiChat(String uid) => 'ai_chat:$uid';
}

final jsonCacheProvider = Provider<JsonCache>(
  (ref) => JsonCache(OfflineDatabase.instance),
);
