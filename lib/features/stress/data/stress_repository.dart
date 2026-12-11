import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/pss4.dart';
import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../../../core/utils/uuid.dart';
import '../domain/stress_models.dart';

/// Saves and reads "Check my stress" results (supabase/stress_checks.sql).
class StressRepository {
  StressRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  String get _uid => _client.auth.currentUser?.id ?? '';
  String get _cacheKey => 'stress_checks:$_uid';

  String get _pendingKey => 'stress_checks_pending:$_uid';

  /// Saves the 4 answers (0-4 each); the database works out the total.
  ///
  /// Without a connection the check is kept on the phone and the result is
  /// worked out here (same scoring), so the user sees it at once and never
  /// has to answer again. [flushPending] uploads it later.
  Future<StressCheck> save(List<int> answers) async {
    final id = newUuidV4();
    final at = DateTime.now();
    try {
      return await _upload(id, answers, at);
    } on PostgrestException {
      rethrow; // the server refused it: retrying would not help
    } catch (e) {
      logDebug('Stress check kept on the phone until online: $e');
      await _queue(id, answers, at);
      return StressCheck(id: id, total: pss4Total(answers), at: at);
    }
  }

  /// Sends checks saved without a connection. Returns true when at least
  /// one reached the server. Never throws.
  Future<bool> flushPending() async {
    if (_uid.isEmpty) return false;
    final pending = await _pending();
    if (pending.isEmpty) return false;
    final left = <Map<String, dynamic>>[];
    var sent = false;
    for (final p in pending) {
      try {
        await _upload(
          p['id'] as String,
          [for (final a in p['answers'] as List) (a as num).toInt()],
          DateTime.parse(p['created_at'] as String),
        );
        sent = true;
      } on PostgrestException catch (e) {
        // 23505: already there (sent before, the answer was lost).
        if (e.code == '23505') {
          sent = true;
        } else {
          logDebug('Stress check not sent yet: $e');
          left.add(p);
        }
      } catch (e) {
        logDebug('Stress check not sent yet: $e');
        left.add(p);
      }
    }
    await _cache.write(_pendingKey, left);
    return sent;
  }

  /// Inserts one check under its own id, so a resend can be recognised.
  Future<StressCheck> _upload(String id, List<int> answers, DateTime at) async {
    final row = await _client
        .from('stress_checks')
        .insert({
          'id': id,
          'q1': answers[0],
          'q2': answers[1],
          'q3': answers[2],
          'q4': answers[3],
          'created_at': at.toUtc().toIso8601String(),
        })
        .select('id, total, created_at')
        .single()
        .timeout(const Duration(seconds: 8));
    return StressCheck.fromJson(row);
  }

  Future<void> _queue(String id, List<int> answers, DateTime at) async {
    final pending = await _pending();
    pending.add({
      'id': id,
      'answers': answers,
      'created_at': at.toUtc().toIso8601String(),
    });
    await _cache.write(_pendingKey, pending);
  }

  Future<List<Map<String, dynamic>>> _pending() async {
    try {
      final raw = await _cache.read(_pendingKey);
      if (raw is! List) return [];
      return [for (final r in raw) Map<String, dynamic>.from(r as Map)];
    } catch (e) {
      logDebug('Pending stress checks not read: $e');
      return [];
    }
  }

  /// Checks still on the phone, shown with the others.
  Future<List<StressCheck>> _pendingChecks() async => [
    for (final p in await _pending())
      StressCheck(
        id: p['id'] as String,
        total: pss4Total([
          for (final a in p['answers'] as List) (a as num).toInt(),
        ]),
        at: DateTime.parse(p['created_at'] as String).toLocal(),
      ),
  ];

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
      return _withPending(list);
    } catch (e) {
      logDebug('Stress checks fetch failed, trying cache: $e');
      final cached = await _cache.read(_cacheKey);
      final pending = await _pendingChecks();
      if (cached is List) {
        return _withPending([
          for (final r in cached)
            StressCheck.fromJson(Map<String, dynamic>.from(r as Map)),
        ], pending);
      }
      if (pending.isNotEmpty) return _withPending(const [], pending);
      rethrow;
    }
  }

  /// Adds the checks still waiting on the phone, newest first.
  Future<List<StressCheck>> _withPending(
    List<StressCheck> list, [
    List<StressCheck>? pending,
  ]) async {
    final extra = pending ?? await _pendingChecks();
    if (extra.isEmpty) return list;
    final ids = {for (final c in list) c.id};
    return [
      ...list,
      for (final c in extra)
        if (!ids.contains(c.id)) c,
    ]..sort((a, b) => b.at.compareTo(a.at));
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
