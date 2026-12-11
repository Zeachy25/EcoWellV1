import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/pss4.dart';
import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/json_cache.dart';
import '../../map/domain/green_space.dart';
import '../domain/queued_visit.dart';
import '../domain/visit_models.dart';
import '../domain/visit_timing.dart';
import 'finish_visit_call.dart';
import 'offline_visit_store.dart';
import 'visit_sync_service.dart';

/// Visits. Online it talks to Supabase exactly as it always did; without a
/// connection every step is written to the phone's `offline_visits` table
/// and [VisitSyncService] uploads it when the network comes back.
class VisitRepository {
  VisitRepository(
    this._client, {
    required OfflineVisitStore store,
    required VisitSyncService sync,
    required ConnectivityService connectivity,
    required JsonCache cache,
  }) : _store = store,
       _sync = sync,
       _connectivity = connectivity,
       _cache = cache;

  final SupabaseClient _client;
  final OfflineVisitStore _store;
  final VisitSyncService _sync;
  final ConnectivityService _connectivity;
  final JsonCache _cache;

  String? get _uid => _client.auth.currentUser?.id;

  /// Resumes the user's open visit at this place, or starts a new one.
  /// Its time in nature only begins at the Start tap ([markStarted]).
  ///
  /// An open visit at a DIFFERENT place, or one left open for longer than
  /// [visitMaxAge], is marked abandoned first. An open visit whose first
  /// answers were never given restarts now: it used to keep the time it was
  /// first opened, so the clock could start at 30 minutes.
  ///
  /// Every open visit is also kept on the phone (a visit started online
  /// under its server id). So when the connection drops in the middle of a
  /// visit, the answers, End visit and Cancel still work, and reopening the
  /// visit offline continues it instead of asking the questions again.
  Future<ActiveVisit> startOrResume(GreenSpace space) async {
    final uid = _uid;
    final start = DateTime.now();

    // The open visit on the phone (started offline, or online and kept).
    if (uid != null) {
      final queued = await _store.active(uid);
      if (queued != null) {
        if (_canResume(queued.placeId, queued.entryTime, space)) {
          if (queued.preAnswers == null) {
            await _store.setEntryTime(queued.id, start);
            return ActiveVisit(id: queued.id, entryTime: start, hasPre: false);
          }
          return ActiveVisit(
            id: queued.id,
            entryTime: queued.entryTime,
            hasPre: true,
            preAnswers: queued.preAnswers,
          );
        }
        await _store.abandon(queued.id);
        await _syncQuietly(
          queued.copyWith(status: QueuedVisitStatus.abandoned),
        );
      }
    }

    if (_connectivity.isOnline) {
      try {
        final online = await _startOnline(space, start);
        await _keepOnPhone(online, space);
        return online;
      } catch (e) {
        logDebug('Start visit online failed, recording offline: $e');
      }
    }
    return _startOffline(space, start);
  }

  /// Copies a visit opened on the server to the phone ([OfflineVisitStore]).
  /// A failure only means this visit needs the connection to go on.
  Future<void> _keepOnPhone(ActiveVisit visit, GreenSpace space) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _store.adopt(
        QueuedVisit(
          id: visit.id,
          userId: uid,
          placeId: space.id,
          placeName: space.name,
          serverVisitId: visit.id,
          entryTime: visit.entryTime,
          preAnswers: visit.preAnswers,
          status: QueuedVisitStatus.inProgress,
        ),
      );
    } catch (e) {
      logDebug('Could not keep the visit on the phone: $e');
    }
  }

  /// An open visit is resumed only at the same place and while it is not
  /// stale.
  static bool _canResume(String placeId, DateTime entry, GreenSpace space) =>
      placeId == space.id && !isStaleVisit(entry: entry, now: DateTime.now());

  Future<ActiveVisit> _startOnline(GreenSpace space, DateTime start) async {
    // The newest open visit. Two open rows (another phone, an old bug) used
    // to make this call fail, and every start then became an offline visit.
    final existing = await _client
        .from('visits')
        .select('id, place_id, entry_time')
        .eq('status', 'in_progress')
        .order('entry_time', ascending: false)
        .limit(1)
        .maybeSingle();

    if (existing != null) {
      final id = existing['id'] as String;
      final entry = DateTime.parse(existing['entry_time'] as String).toLocal();
      if (_canResume(existing['place_id'] as String, entry, space)) {
        final pre = await _client
            .from('assessments')
            .select('q1, q2, q3, q4')
            .eq('visit_id', id)
            .eq('type', 'pre')
            .limit(1)
            .maybeSingle();
        if (pre != null) {
          return ActiveVisit(
            id: id,
            entryTime: entry,
            hasPre: true,
            preAnswers: [
              for (final q in const ['q1', 'q2', 'q3', 'q4'])
                (pre[q] as num?)?.toInt() ?? 0,
            ],
          );
        }
        await _client
            .from('visits')
            .update({'entry_time': start.toUtc().toIso8601String()})
            .eq('id', id);
        return ActiveVisit(id: id, entryTime: start, hasPre: false);
      }
      await abandonVisit(id);
    }

    final created = await _client
        .from('visits')
        .insert({
          'user_id': _uid,
          'place_id': space.id,
          'entry_time': start.toUtc().toIso8601String(),
        })
        .select('id')
        .single();
    return ActiveVisit(
      id: created['id'] as String,
      entryTime: start,
      hasPre: false,
    );
  }

  Future<ActiveVisit> _startOffline(GreenSpace space, DateTime start) async {
    final uid = _uid;
    if (uid == null) {
      throw StateError('Sign in to start a visit.');
    }
    final queued = await _store.start(
      userId: uid,
      placeId: space.id,
      placeName: space.name,
      entryTime: start,
    );
    return ActiveVisit(
      id: queued.id,
      entryTime: queued.entryTime,
      hasPre: queued.preAnswers != null,
    );
  }

  /// The visit's time in nature begins at [time] (right after the first
  /// questions). A failure here is not fatal, the finish sends the start
  /// time again.
  Future<void> markStarted(String visitId, DateTime time) async {
    final queued = await _store.find(visitId);
    if (queued != null) {
      await _store.setEntryTime(visitId, time);
      final serverId = queued.serverVisitId;
      if (serverId == null || !_connectivity.isOnline) return;
      visitId = serverId;
    }
    await _client
        .from('visits')
        .update({'entry_time': time.toUtc().toIso8601String()})
        .eq('id', visitId);
  }

  /// Counts a tap on Start for Breathing or Grounding during the visit, for
  /// the visit summary (supabase/visit_exercises.sql). Best effort: a tap
  /// without a connection is not counted.
  Future<void> recordExercise(String visitId, String exercise) async {
    try {
      final queued = await _store.find(visitId);
      if (queued != null) {
        final serverId = queued.serverVisitId;
        if (serverId == null || !_connectivity.isOnline) return;
        visitId = serverId;
      }
      await _client.rpc(
        'record_visit_exercise',
        params: {'p_visit_id': visitId, 'p_exercise': exercise},
      );
    } catch (e) {
      logDebug('Could not record the $exercise exercise: $e');
    }
  }

  /// Saves the "before" PSS-4 answers (4 numbers, 0-4 each). They are kept
  /// on the phone first, so they are never lost or asked again when the
  /// connection drops; online they are uploaded right away.
  Future<void> savePreAssessment(String visitId, List<int> answers) async {
    final queued = await _store.find(visitId);
    if (queued != null) {
      await _store.savePre(visitId, answers);
      // Not awaited: the visit starts at once, the upload follows.
      unawaited(_syncQuietly(queued.copyWith(preAnswers: answers)));
      return;
    }
    await _client.from('assessments').insert({
      'visit_id': visitId,
      'user_id': _uid,
      'type': 'pre',
      'q1': answers[0],
      'q2': answers[1],
      'q3': answers[2],
      'q4': answers[3],
    });
  }

  /// Saves the "after" answers + Quiet Score and closes the visit: it ran
  /// from [entryTime] (Start) to [exitTime] (End visit).
  ///
  /// Online this is one atomic database call (`finish_visit`). Offline the
  /// answers are queued, a locally calculated result is returned at once and
  /// the real one replaces it as soon as the queue is synced.
  Future<VisitResult> finishVisit(
    String visitId,
    List<int> answers,
    int quietRating, {
    required DateTime exitTime,
    DateTime? entryTime,
  }) async {
    final queued = await _store.find(visitId);
    if (queued == null) {
      return VisitResult.fromJson(
        await callFinishVisit(
          _client,
          visitId: visitId,
          answers: answers,
          quietRating: quietRating,
          exitTime: exitTime,
          entryTime: entryTime,
        ),
      );
    }
    if (entryTime != null) await _store.setEntryTime(visitId, entryTime);

    await _store.finish(visitId, answers, quietRating, exitTime: exitTime);
    final finished = await _store.find(visitId) ?? queued;

    if (_connectivity.isOnline) {
      try {
        final serverResult = await _sync.syncVisit(finished);
        if (serverResult != null) return serverResult;
      } catch (e) {
        logDebug('Finish visit sync failed, will retry later: $e');
      }
    }
    return _localResult(finished, answers);
  }

  /// The user's open visit (if any), with the place name. A visit recorded
  /// offline is shown first, so Home can resume it without a connection.
  Future<ActiveVisitInfo?> fetchActiveVisit() async {
    final uid = _uid;
    if (uid != null) {
      final queued = await _store.active(uid);
      if (queued != null &&
          isStaleVisit(entry: queued.entryTime, now: DateTime.now())) {
        // Left open for too long (the app was closed): not offered on Home
        // as "Continue"; it is closed the next time a visit starts.
        return null;
      }
      if (queued != null) {
        return ActiveVisitInfo(
          // The server id once it exists, so logs of linked activities
          // (and other writes) can go straight to Supabase.
          visitId: queued.serverVisitId ?? queued.id,
          placeId: queued.placeId,
          placeName: queued.placeName,
          entryTime: queued.entryTime,
          answeredArrival: queued.preAnswers != null,
        );
      }
    }

    if (!_connectivity.isOnline) return null;
    Map<String, dynamic>? row;
    try {
      row = await _client
          .from('visits')
          .select('id, place_id, entry_time, green_spaces(name)')
          .eq('status', 'in_progress')
          .order('entry_time', ascending: false)
          .limit(1)
          .maybeSingle();
    } catch (e) {
      // No connection after all: no open visit is known on the phone.
      logDebug('Open visit not loaded: $e');
      return null;
    }
    if (row == null) return null;
    final entry = DateTime.parse(row['entry_time'] as String).toLocal();
    if (isStaleVisit(entry: entry, now: DateTime.now())) return null;
    final place = row['green_spaces'];
    return ActiveVisitInfo(
      visitId: row['id'] as String,
      placeId: row['place_id'] as String,
      placeName: place is Map
          ? ((place['name'] as String?) ?? 'a green space')
          : 'a green space',
      entryTime: entry,
    );
  }

  Future<void> abandonVisit(String visitId) async {
    final queued = await _store.find(visitId);
    if (queued != null) {
      await _store.abandon(visitId);
      final updated = await _store.find(visitId);
      await _syncQuietly(
        updated ?? queued.copyWith(status: QueuedVisitStatus.abandoned),
      );
      return;
    }
    await _client
        .from('visits')
        .update({
          'status': 'abandoned',
          'exit_time': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', visitId);
  }

  /// Uploads a queued visit when the network is up, but never fails the UI:
  /// the row stays queued and the next sync picks it up.
  Future<void> _syncQuietly(QueuedVisit visit) async {
    if (!_connectivity.isOnline) return;
    try {
      await _sync.syncVisit(visit);
    } catch (e) {
      logDebug('Queued visit sync failed, will retry later: $e');
    }
  }

  /// Result shown right away when the visit was saved on the phone.
  /// Scores use the same rule as the database (items 2 and 3 reversed);
  /// the streak is whatever the last synced profile had, because the server
  /// decides the final streak when the queue is uploaded.
  Future<VisitResult> _localResult(QueuedVisit visit, List<int> answers) async {
    final pre = pss4Total(visit.preAnswers ?? const [0, 0, 0, 0]);
    final post = pss4Total(answers);
    final streak = await _cachedStreak();
    return VisitResult(
      preScore: pre,
      postScore: post,
      stressReductionScore: pre - post,
      streakCount: streak,
      longestStreak: streak,
    );
  }

  /// The last synced profile's streak, or 0 when it was never cached.
  Future<int> _cachedStreak() async {
    final raw = await _cache.read(CacheKeys.profile);
    final streak = raw is Map ? raw['streak_count'] : null;
    return streak is num ? streak.toInt() : 0;
  }
}

final visitRepositoryProvider = Provider<VisitRepository>(
  (ref) => VisitRepository(
    Supabase.instance.client,
    store: ref.watch(offlineVisitStoreProvider),
    sync: ref.watch(visitSyncServiceProvider),
    connectivity: ref.watch(connectivityServiceProvider),
    cache: ref.watch(jsonCacheProvider),
  ),
);
