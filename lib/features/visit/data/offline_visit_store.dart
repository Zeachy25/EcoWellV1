import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/local_cipher.dart';
import '../../../core/offline/offline_database.dart';
import '../../../core/offline/offline_table.dart';
import '../../../core/utils/uuid.dart';
import '../domain/queued_visit.dart';

/// Reads and writes the `offline_visits` table: the phone's copy of visits
/// that Supabase has not seen yet (or is only half-way through).
class OfflineVisitStore {
  OfflineVisitStore(this._offline, [LocalCipher? cipher])
    : _cipher = cipher ?? LocalCipher.instance;
  final OfflineDatabase _offline;

  /// PSS-4 answers are health data, so they are encrypted on the phone.
  final LocalCipher _cipher;

  late final _table = OfflineTable(_offline, 'offline_visits');

  /// The visit that is still open for this user, if any.
  Future<QueuedVisit?> active(String userId) async {
    final rows = await _table.rows(
      where: 'user_id = ? AND status = ?',
      whereArgs: [userId, QueuedVisitStatus.inProgress.name],
    );
    return rows.isEmpty ? null : await _fromRow(rows.first);
  }

  Future<QueuedVisit?> find(String id) async {
    final rows = await _table.rows(where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : await _fromRow(rows.first);
  }

  /// Rows still waiting to reach the server, oldest first.
  Future<List<QueuedVisit>> pending(String userId) async {
    final rows = await _table.rows(
      where: 'user_id = ? AND status != ?',
      whereArgs: [userId, QueuedVisitStatus.inProgress.name],
      orderBy: 'updated_at',
    );
    return Future.wait(rows.map(_fromRow));
  }

  /// Opens a visit at [placeId] that began at [entryTime], keeping any open
  /// visit at another place by marking it abandoned (the server does the
  /// same for online visits).
  Future<QueuedVisit> start({
    required String userId,
    required String placeId,
    required String placeName,
    required DateTime entryTime,
  }) async {
    final open = await active(userId);
    if (open != null) {
      if (open.placeId == placeId) return open;
      await abandon(open.id);
    }
    final visit = QueuedVisit(
      id: _newId(),
      userId: userId,
      placeId: placeId,
      placeName: placeName,
      entryTime: entryTime,
      status: QueuedVisitStatus.inProgress,
    );
    await _table.insert(await _toRow(visit));
    return visit;
  }

  /// Keeps a copy of a visit that was opened on the server, so it can go on
  /// (answers, End visit, Cancel) even when the connection drops halfway.
  /// Its id is the server id, so the upload later finds the same row.
  /// Nothing changes when the phone already has this visit.
  Future<void> adopt(QueuedVisit visit) async {
    if (await find(visit.id) != null) return;
    final open = await active(visit.userId);
    if (open != null && open.id != visit.id) await abandon(open.id);
    await _table.insert(await _toRow(visit));
  }

  Future<void> savePre(String id, List<int> answers) async => _table.update(
    id,
    {'pre_answers': await _cipher.encrypt(_encodeAnswers(answers))},
  );

  /// The visit's start: Start was tapped, or a visit that never got its
  /// first answers was opened again.
  Future<void> setEntryTime(String id, DateTime entryTime) => _table.update(
    id,
    {'entry_time': entryTime.toUtc().millisecondsSinceEpoch},
  );

  Future<void> finish(
    String id,
    List<int> answers,
    int quietRating, {
    required DateTime exitTime,
  }) async {
    return _table.update(id, {
      'post_answers': await _cipher.encrypt(_encodeAnswers(answers)),
      'quiet_rating': quietRating,
      'exit_time': exitTime.toUtc().millisecondsSinceEpoch,
      'status': QueuedVisitStatus.pendingSync.name,
    });
  }

  Future<void> abandon(String id) =>
      _table.update(id, {'status': QueuedVisitStatus.abandoned.name});

  Future<void> remove(String id) => _table.delete(id);

  /// Records the Supabase id once the visit row has been created there.
  Future<void> attachServerId(String id, String serverVisitId) =>
      _table.update(id, {'server_visit_id': serverVisitId});

  Future<Map<String, Object?>> _toRow(QueuedVisit v) async => {
    'id': v.id,
    'user_id': v.userId,
    'place_id': v.placeId,
    'place_name': v.placeName,
    'server_visit_id': v.serverVisitId,
    'entry_time': v.entryTime.toUtc().millisecondsSinceEpoch,
    'exit_time': v.exitTime?.toUtc().millisecondsSinceEpoch,
    'pre_answers': v.preAnswers == null
        ? null
        : await _cipher.encrypt(_encodeAnswers(v.preAnswers!)),
    'post_answers': v.postAnswers == null
        ? null
        : await _cipher.encrypt(_encodeAnswers(v.postAnswers!)),
    'quiet_rating': v.quietRating,
    'status': v.status.name,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };

  Future<QueuedVisit> _fromRow(Map<String, Object?> row) async => QueuedVisit(
    id: row['id'] as String,
    userId: row['user_id'] as String,
    placeId: row['place_id'] as String,
    placeName: row['place_name'] as String,
    serverVisitId: row['server_visit_id'] as String?,
    entryTime: DateTime.fromMillisecondsSinceEpoch(
      row['entry_time'] as int,
      isUtc: true,
    ).toLocal(),
    exitTime: switch (row['exit_time']) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(
        ms,
        isUtc: true,
      ).toLocal(),
      _ => null,
    },
    preAnswers: _decodeAnswers(
      await _cipher.decryptOrNull(row['pre_answers'] as String?),
    ),
    postAnswers: _decodeAnswers(
      await _cipher.decryptOrNull(row['post_answers'] as String?),
    ),
    quietRating: row['quiet_rating'] as int?,
    status: QueuedVisitStatus.values.byName(row['status'] as String),
  );

  static String _encodeAnswers(List<int> answers) => answers.join(',');

  static List<int>? _decodeAnswers(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(',');
    if (parts.length != 4) return null;
    return [for (final p in parts) int.tryParse(p) ?? 0];
  }

  /// A UUID, so the same id can become the server row id (see
  /// `VisitSyncService`). That keeps a retried upload from creating a
  /// second visit.
  static String _newId() => newUuidV4();
}

final offlineVisitStoreProvider = Provider<OfflineVisitStore>(
  (ref) => OfflineVisitStore(OfflineDatabase.instance),
);
