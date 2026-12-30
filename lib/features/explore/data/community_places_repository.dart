import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/community_place.dart';

/// "Discovered by the community": popular places that are not registered
/// green spaces (supabase/community_places.sql). Kept on the phone so the
/// row still shows offline.
class CommunityPlacesRepository {
  CommunityPlacesRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  /// Best first (most different users). Empty when no place is popular
  /// yet, or when the SQL has not been run and nothing is saved.
  Future<List<CommunityPlace>> fetch({int limit = 50}) async {
    final key = CacheKeys.communityPlaces(_client.auth.currentUser?.id ?? '');
    try {
      final res = await _client
          .rpc('get_community_places', params: {'p_limit': limit})
          .timeout(const Duration(seconds: 8));
      await _cache.write(key, res);
      return CommunityPlace.parseList(res);
    } catch (e) {
      logDebug('Community places failed, trying cache: $e');
      return CommunityPlace.parseList(await _cache.read(key));
    }
  }

  /// Hides the place for this user at once, and for everyone when enough
  /// different users report it.
  Future<void> report(String placeId, PlaceReportReason reason) =>
      _client.rpc<void>(
        'report_user_place',
        params: {'p_user_place_id': placeId, 'p_reason': reason.key},
      );
}

final communityPlacesRepositoryProvider = Provider<CommunityPlacesRepository>(
  (ref) => CommunityPlacesRepository(
    Supabase.instance.client,
    ref.watch(jsonCacheProvider),
  ),
);

final communityPlacesProvider = FutureProvider<List<CommunityPlace>>(
  (ref) => ref.watch(communityPlacesRepositoryProvider).fetch(),
);
