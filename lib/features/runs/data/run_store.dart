import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/offline/local_cipher.dart';
import '../../../core/offline/offline_database.dart';
import '../../../core/offline/offline_table.dart';
import '../domain/run_models.dart';

/// Reads and writes the `offline_runs` table: the phone's copy of every
/// Quick Run. While a run is being recorded the row is a checkpoint
/// (`active`); once finished it waits for the network (`pendingSync`) and
/// is finally kept as offline history (`synced`).
class RunStore {
  RunStore(this._offline, [LocalCipher? cipher])
    : _cipher = cipher ?? LocalCipher.instance;
  final OfflineDatabase _offline;

  /// The GPS path shows where the user walks, so it is encrypted.
  final LocalCipher _cipher;

  late final _table = OfflineTable(_offline, 'offline_runs');

  /// The run that is currently being recorded, if any (used to recover
  /// after the app was killed mid-run).
  Future<RunRecord?> active(String userId) async {
    final rows = await _table.rows(
      where: 'user_id = ? AND status = ?',
      whereArgs: [userId, RunStatus.active.name],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : RunRecord.fromRow(await _readable(rows.first));
  }

  /// Finished runs for the history list, newest first.
  Future<List<RunRecord>> history(String userId) async {
    final rows = await _table.rows(
      where: 'user_id = ? AND status != ?',
      whereArgs: [userId, RunStatus.active.name],
      orderBy: 'started_at DESC',
    );
    final readable = await Future.wait(rows.map(_readable));
    return readable.map(RunRecord.fromRow).whereType<RunRecord>().toList();
  }

  /// Finished runs still waiting to reach the server, oldest first.
  Future<List<RunRecord>> pendingSync(String userId) async {
    final rows = await _table.rows(
      where: 'user_id = ? AND status = ?',
      whereArgs: [userId, RunStatus.pendingSync.name],
      orderBy: 'started_at',
    );
    final readable = await Future.wait(rows.map(_readable));
    return readable.map(RunRecord.fromRow).whereType<RunRecord>().toList();
  }

  /// Inserts or replaces the row with the same id (checkpoint refresh).
  Future<void> save(RunRecord record) async =>
      _table.insert(await _toRow(record), replace: true);

  Future<void> remove(String id) => _table.delete(id);

  /// The run reached the server; keep the row as offline history.
  Future<void> markSynced(String id) =>
      _table.update(id, {'status': RunStatus.synced.name});

  /// The row with its personal columns decrypted (older rows are plain
  /// already).
  Future<Map<String, Object?>> _readable(Map<String, Object?> row) async => {
    ...row,
    'path': await _cipher.decryptOrNull(row['path'] as String?),
    'description': await _cipher.decryptOrNull(row['description'] as String?),
    'private_notes': await _cipher.decryptOrNull(
      row['private_notes'] as String?,
    ),
  };

  Future<Map<String, Object?>> _toRow(RunRecord r) async => {
    'id': r.id,
    'user_id': r.userId,
    'activity_type': r.type.wire,
    'started_at': r.startedAt.toUtc().millisecondsSinceEpoch,
    'ended_at': r.endedAt.toUtc().millisecondsSinceEpoch,
    'distance_m': r.distanceMeters,
    'duration_s': r.durationSeconds,
    'moving_s': r.movingSeconds,
    'path': await _cipher.encrypt(
      jsonEncode([for (final p in r.path) p.toJson()]),
    ),
    'status': r.status.name,
    'title': r.title,
    'description': await _cipher.encryptOrNull(r.description),
    'feeling': r.feeling,
    'private_notes': await _cipher.encryptOrNull(r.privateNotes),
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };
}

final runStoreProvider = Provider<RunStore>(
  (ref) => RunStore(OfflineDatabase.instance),
);
