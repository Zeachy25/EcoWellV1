import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import 'offline_database.dart';

/// One table of the local database whose rows have a text `id` and an
/// `updated_at` column (milliseconds), like `offline_visits` and
/// `offline_runs`. The queue stores build on it.
class OfflineTable {
  const OfflineTable(this._offline, this.name);

  final OfflineDatabase _offline;
  final String name;

  Future<List<Map<String, Object?>>> rows({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) async {
    final db = await _offline.database;
    return db.query(
      name,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
    );
  }

  /// Inserts [row]; with [replace], a row with the same id is overwritten.
  Future<void> insert(Map<String, Object?> row, {bool replace = false}) async {
    final db = await _offline.database;
    await db.insert(
      name,
      row,
      conflictAlgorithm: replace ? ConflictAlgorithm.replace : null,
    );
  }

  /// Changes some columns of one row and stamps `updated_at`.
  Future<void> update(String id, Map<String, Object?> values) async {
    final db = await _offline.database;
    await db.update(
      name,
      {...values, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(String id) async {
    final db = await _offline.database;
    await db.delete(name, where: 'id = ?', whereArgs: [id]);
  }
}
