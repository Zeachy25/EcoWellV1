import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../domain/queued_visit.dart';
import '../domain/visit_models.dart';
import 'finish_visit_call.dart';
import 'offline_visit_store.dart';
import 'visit_times_store.dart';

/// Sends visits that were recorded offline to Supabase.
///
/// It runs when the network comes back, when the app is opened again, and
/// right after a visit is finished while online. A local row is removed only
/// after the server has confirmed it, so a failed attempt is simply retried
/// later and nothing the user typed is lost.
///
/// Upload order for one visit: create the row (with the original entry
/// time) -> save the "before" answers -> close the visit through the
/// `finish_visit` RPC, which computes the scores and the streak.
class VisitSyncService {
  VisitSyncService({
    required SupabaseClient client,
    required OfflineVisitStore store,
    VisitTimesStore? times,
  }) : _client = client,
       _store = store,
       _times = times;

  final SupabaseClient _client;
  final OfflineVisitStore _store;

  /// Arrival and departure of finished visits ([sendPlaceTimes]).
  final VisitTimesStore? _times;

  /// Chained so two syncs never upload the same visit twice.
  Future<void> _last = Future<void>.value();

  /// Uploads every queued visit of the signed-in user.
  /// Returns true when at least one visit reached the server.
  Future<bool> syncAll() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return false;
    final queued = await _store.pending(uid);
    if (queued.isEmpty) {
      await sendPlaceTimes();
      return false;
    }

    var synced = false;
    for (final visit in queued) {
      try {
        await syncVisit(visit);
        synced = true;
      } catch (e) {
        logDebug('Visit sync failed (${visit.id}): $e');
      }
    }
    if (synced) logDebug('Visit sync: sent ${queued.length} queued visit(s)');
    await sendPlaceTimes();
    return synced;
  }

  /// Saves when the user arrived at and left the place of each finished
  /// visit (`visits.arrived_at`, `departed_at`). A visit still queued on
  /// the phone waits until it is uploaded. Never throws: what fails stays
  /// on the phone and is sent on a later sync.
  Future<void> sendPlaceTimes() async {
    final times = _times;
    // Signed out there is nothing to send: sign-out clears the phone's times.
    if (times == null) return;
    try {
      for (final p in await times.pendingPlaceTimes()) {
        if (p.sent || p.isEmpty) continue;
        if (await _store.find(p.visitId) != null) continue; // not uploaded
        try {
          await _client
              .from('visits')
              .update({
                if (p.arrived != null)
                  'arrived_at': p.arrived!.toUtc().toIso8601String(),
                if (p.departed != null)
                  'departed_at': p.departed!.toUtc().toIso8601String(),
              })
              .eq('id', p.visitId);
          await times.markSent(p);
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST204') {
            // No such columns yet: supabase/visit_times.sql was not run.
            logDebug('visits has no arrived_at/departed_at yet');
            return;
          }
          logDebug('Could not save the visit place times (${p.visitId}): $e');
        }
      }
    } catch (e) {
      logDebug('Visit place times sync failed: $e');
    }
  }

  /// Uploads one visit. Returns the server's result when the visit was
  /// finished by this call, otherwise null. Throws when the upload fails
  /// (the row stays queued and is retried later).
  Future<VisitResult?> syncVisit(QueuedVisit visit) {
    final next = _last.then((_) => _sync(visit));
    _last = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<VisitResult?> _sync(QueuedVisit visit) async {
    var v = visit;

    if (v.serverVisitId == null) {
      v = v.copyWith(serverVisitId: await _createServerRow(v));
      await _store.attachServerId(visit.id, v.serverVisitId!);
    }

    // The assessment may already exist (uploaded right after the questions,
    // or by an earlier attempt), so it is only added when missing; a
    // duplicate key (23505) also just means "already uploaded".
    if (v.preAnswers != null && !await _hasPre(v.serverVisitId!)) {
      final a = v.preAnswers!;
      try {
        await _client.from('assessments').insert({
          'visit_id': v.serverVisitId,
          'user_id': v.userId,
          'type': 'pre',
          'q1': a[0],
          'q2': a[1],
          'q3': a[2],
          'q4': a[3],
        });
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
      }
    }

    switch (v.status) {
      case QueuedVisitStatus.inProgress:
        return null; // still open on the phone, only mirrored on the server

      case QueuedVisitStatus.abandoned:
        await _client
            .from('visits')
            .update({
              'status': 'abandoned',
              'exit_time': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', v.serverVisitId!);
        await _store.remove(visit.id);
        return null;

      case QueuedVisitStatus.pendingSync:
        final res = await callFinishVisit(
          _client,
          visitId: v.serverVisitId!,
          answers: v.postAnswers!,
          quietRating: v.quietRating!,
          // Rows queued by an older app version have no exit time: they
          // close now, as they always did.
          exitTime: v.exitTime ?? DateTime.now(),
          // The server row may have been created before the entry time was
          // reset on the phone.
          entryTime: v.entryTime,
        );
        await _store.remove(visit.id);
        return VisitResult.fromJson(res);
    }
  }
}

/// Matches a UUID such as the ids `OfflineVisitStore` gives new visits.
final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

extension on VisitSyncService {
  /// Whether the visit's "before" answers are already on the server.
  Future<bool> _hasPre(String serverVisitId) async {
    final rows = await _client
        .from('assessments')
        .select('id')
        .eq('visit_id', serverVisitId)
        .eq('type', 'pre')
        .limit(1);
    return rows.isNotEmpty;
  }

  /// Creates the `visits` row and returns its id.
  ///
  /// New visits have a UUID as their local id, and the row is created with
  /// that same id ("insert unless it exists", ON CONFLICT (id) DO NOTHING).
  /// So if the app dies after the insert but before the id is saved on the
  /// phone, the retry finds the row instead of creating a second visit. A
  /// clash on any other unique rule still throws, and the visit stays queued.
  ///
  /// Visits queued by an older app version have a "local-..." id, which the
  /// server cannot use, so they still get a server-generated id.
  Future<String> _createServerRow(QueuedVisit v) async {
    final row = {
      'user_id': v.userId,
      'place_id': v.placeId,
      'entry_time': v.entryTime.toUtc().toIso8601String(),
    };
    if (!_uuidPattern.hasMatch(v.id)) {
      final created = await _client
          .from('visits')
          .insert(row)
          .select('id')
          .single();
      return created['id'] as String;
    }
    await _client
        .from('visits')
        .upsert({'id': v.id, ...row}, onConflict: 'id', ignoreDuplicates: true);
    return v.id;
  }
}

final visitSyncServiceProvider = Provider<VisitSyncService>(
  (ref) => VisitSyncService(
    client: Supabase.instance.client,
    store: ref.watch(offlineVisitStoreProvider),
    times: ref.watch(visitTimesStoreProvider),
  ),
);
