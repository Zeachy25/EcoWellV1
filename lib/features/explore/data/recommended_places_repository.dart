import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/recommended_place.dart';

/// Loads the visit and rating totals of every green space
/// (supabase/recommended_rankings.sql). Kept on the phone so Home, Explore
/// and "See all" still show recommendations offline.
class RecommendedPlacesRepository {
  RecommendedPlacesRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  /// Every green space with its totals (by name); the app ranks them with
  /// [rankPlaces]. Empty when the SQL has not been run yet and nothing is
  /// saved.
  Future<List<RecommendedPlace>> fetch() async {
    try {
      final res = await _client
          .rpc('get_recommended_places')
          .timeout(const Duration(seconds: 8));
      await _cache.write(CacheKeys.recommendedPlaces, res);
      return parseRecommended(res);
    } catch (e) {
      logDebug('Recommended places failed, trying cache: $e');
      final cached = await _cache.read(CacheKeys.recommendedPlaces);
      if (cached is List) return parseRecommended(cached);
      return const [];
    }
  }
}

List<RecommendedPlace> parseRecommended(Object? rows) => [
  for (final r in (rows as List<dynamic>? ?? const []))
    if (r is Map) ?RecommendedPlace.fromJson(Map<String, dynamic>.from(r)),
];

final recommendedPlacesRepositoryProvider =
    Provider<RecommendedPlacesRepository>(
      (ref) => RecommendedPlacesRepository(
        Supabase.instance.client,
        ref.watch(jsonCacheProvider),
      ),
    );

/// Every green space with its score, best first.
final recommendedPlacesProvider = FutureProvider<List<RecommendedPlace>>(
  (ref) => ref.watch(recommendedPlacesRepositoryProvider).fetch(),
);
