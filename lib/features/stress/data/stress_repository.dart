import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/stress_models.dart';

/// Saves and reads "Check my stress" results (supabase/stress_checks.sql).
class StressRepository {
  StressRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  String get _uid => _client.auth.currentUser?.id ?? '';
  String get _cacheKey => 'stress_checks:$_uid';

  /// Saves the 4 answers (0-4 each); the database works out the total.
  Future<StressCheck> save(List<int> answers) async {
    final row = await _client
        .from('stress_checks')
        .insert({
          'q1': answers[0],
          'q2': answers[1],
          'q3': answers[2],
          'q4': answers[3],
        })
        .select('id, total, created_at')
        .single()
        .timeout(const Duration(seconds: 8));
    return StressCheck.fromJson(row);
  }

  /// The last [days] days of checks, newest first. The last copy is kept
  /// on the phone, so the chart still shows offline.
  Future<List<StressCheck>> fetchChecks({int days = 180}) async {
    final since = DateTime.now().subtract(Duration(days: days)).toUtc();
    try {
      final res = await _client
          .from('stress_checks')
          .select('id, total, created_at')
          .gte('created_at', since.toIso8601String())
          .order('created_at', ascending: false)
          .limit(500)
          .timeout(const Duration(seconds: 8));
      final list = [
        for (final r in res) StressCheck.fromJson(Map<String, dynamic>.from(r)),
      ];
      try {
        await _cache.write(_cacheKey, [for (final c in list) c.toJson()]);
      } catch (e) {
        logDebug('Could not cache stress checks: $e');
      }
      return list;
    } catch (e) {
      logDebug('Stress checks fetch failed, trying cache: $e');
      final cached = await _cache.read(_cacheKey);
      if (cached is List) {
        return [
          for (final r in cached)
            StressCheck.fromJson(Map<String, dynamic>.from(r as Map)),
        ];
      }
      rethrow;
    }
  }
}

final stressRepositoryProvider = Provider<StressRepository>(
  (ref) => StressRepository(
    Supabase.instance.client,
    ref.watch(jsonCacheProvider),
  ),
);

/// The signed-in user's stress checks, newest first.
final stressChecksProvider = FutureProvider.autoDispose<List<StressCheck>>(
  (ref) => ref.watch(stressRepositoryProvider).fetchChecks(),
);
