import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/visit_habits.dart';

/// The signed-in user's visit habits from their last 60 days of finished
/// visits (at most 60): when they usually go and when it calms them most.
/// Used by the "best time outside" line. Kept in the offline cache, so
/// the line still knows the habits without a connection.
///
/// Null when nobody is signed in or nothing could be loaded; the line then
/// falls back to the weather alone. Invalidate after a visit is finished.
final visitHabitsProvider = FutureProvider.autoDispose<VisitHabits?>((
  ref,
) async {
  final client = Supabase.instance.client;
  final uid = client.auth.currentUser?.id;
  if (uid == null) return null;
  final cache = ref.watch(jsonCacheProvider);
  final key = CacheKeys.visitHabits(uid);

  try {
    final since = DateTime.now().subtract(const Duration(days: 60));
    final rows = await client
        .from('visit_summaries')
        .select('entry_time, stress_reduction_score')
        .eq('user_id', uid)
        .eq('status', 'completed')
        .gte('entry_time', since.toUtc().toIso8601String())
        .order('entry_time', ascending: false)
        .limit(60)
        .timeout(const Duration(seconds: 6));
    final samples = <VisitSample>[
      for (final r in rows)
        if (DateTime.tryParse('${r['entry_time']}') case final t?)
          VisitSample(
            start: t.toLocal(),
            reduction: (r['stress_reduction_score'] as num?)?.toInt(),
          ),
    ];
    await cache.write(key, [for (final s in samples) s.toJson()]);
    return VisitHabits.from(samples);
  } catch (e) {
    logDebug('Visit habits not loaded, trying the cache: $e');
    final cached = await cache.read(key);
    if (cached is! List) return null;
    return VisitHabits.from([
      for (final j in cached)
        if (VisitSample.fromJson(j) case final s?) s,
    ]);
  }
});
