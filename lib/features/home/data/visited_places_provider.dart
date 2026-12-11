import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';

/// Ids of the green spaces where the signed-in user has finished at least
/// one visit. Home's "Green spaces" list puts the others first. Cached on
/// the phone for offline use (cleared on sign-out); refreshed with Home's
/// pull-to-refresh and on the next app open.
final visitedPlaceIdsProvider = FutureProvider<Set<String>>((ref) async {
  final client = Supabase.instance.client;
  final uid = client.auth.currentUser?.id;
  if (uid == null) return const {};
  final cache = ref.watch(jsonCacheProvider);
  final key = CacheKeys.visitedPlaces(uid);
  try {
    final rows = await client
        .from('visits')
        .select('place_id')
        .eq('user_id', uid)
        .eq('status', 'completed')
        .timeout(const Duration(seconds: 6));
    final ids = {
      for (final r in rows)
        if (r['place_id'] is String) r['place_id'] as String,
    };
    await cache.write(key, ids.toList());
    return ids;
  } catch (e) {
    logDebug('Visited places not loaded, trying the cache: $e');
    final cached = await cache.read(key);
    return {
      if (cached is List)
        for (final id in cached)
          if (id is String) id,
    };
  }
});
