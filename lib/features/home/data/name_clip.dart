import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';

class NameClip {
  NameClip(this._client, this._cache);

  static const _version = 2;
  static const _legacyPeriods = ['morning', 'afternoon', 'evening'];

  final SupabaseClient _client;
  final JsonCache _cache;

  String _first(String fullName) {
    final trimmed = fullName.trim();
    return trimmed.isEmpty ? '' : trimmed.split(RegExp(r'\s+')).first;
  }

  Future<File> _file(String uid) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/name_$uid.mp3');
  }

  Future<bool> _isCurrent(String uid, String name) async {
    final meta = await _cache.read(CacheKeys.nameClip(uid));
    return meta is Map &&
        meta['name'] == name &&
        meta['v'] == _version &&
        await (await _file(uid)).exists();
  }

  Future<String?> cachedPath(String uid, String fullName) async {
    final name = _first(fullName);
    if (name.isEmpty || !await _isCurrent(uid, name)) return null;
    return (await _file(uid)).path;
  }

  /// Makes sure the spoken first name is saved on the phone. Returns true
  /// when the clip is ready, false when it could not be created (the reason
  /// is logged; the caller may retry later).
  Future<bool> ensure(String uid, String fullName) {
    final name = _first(fullName);
    if (name.isEmpty || uid.isEmpty) return Future.value(false);
    final key = '$uid:$name';
    return _inflight[key] ??= _ensure(uid, name).whenComplete(() {
      _inflight.remove(key);
    });
  }

  final _inflight = <String, Future<bool>>{};

  Future<bool> _ensure(String uid, String name) async {
    try {
      if (await _isCurrent(uid, name)) return true;
      final res = await _client.functions
          .invoke('greeting-clip', body: {'name': name})
          .timeout(const Duration(seconds: 20));
      final bytes = _audioBytes(res.data);
      if (res.status != 200 || bytes == null) {
        logDebug(
          'Name clip not created: HTTP ${res.status}, '
          'response ${res.data.runtimeType}',
        );
        return false;
      }
      await (await _file(uid)).writeAsBytes(bytes, flush: true);
      await _cache.write(CacheKeys.nameClip(uid), {
        'name': name,
        'v': _version,
      });
      return true;
    } on FunctionException catch (e) {
      // greeting-clip answered with an error status (see its log in Supabase).
      logDebug('Name clip not created: HTTP ${e.status}, ${e.details}');
      return false;
    } catch (e) {
      logDebug('Name clip not created: $e');
      return false;
    }
  }

  /// The MP3 bytes from the function response, or null if it is not audio.
  static Uint8List? _audioBytes(Object? data) {
    final bytes = switch (data) {
      final Uint8List b => b,
      final List<int> list => Uint8List.fromList(list),
      _ => null,
    };
    return bytes == null || bytes.isEmpty ? null : bytes;
  }

  /// Removes this user's name recording from the phone, so it is not left
  /// behind on a shared phone after sign-out. The cache entry is removed by
  /// `JsonCache.clearPersonal`.
  Future<void> deleteFor(String uid) async {
    if (uid.isEmpty) return;
    try {
      final file = await _file(uid);
      if (await file.exists()) await file.delete();
    } catch (e) {
      logDebug('Could not delete the name clip: $e');
    }
    await cleanupLegacy(uid);
  }

  Future<void> cleanupLegacy(String uid) async {
    if (uid.isEmpty) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      for (final period in _legacyPeriods) {
        final file = File('${dir.path}/greeting_${uid}_$period.mp3');
        if (await file.exists()) await file.delete();
      }
    } catch (e) {
      logDebug('Legacy greeting cleanup failed: $e');
    }
  }
}

final nameClipProvider = Provider<NameClip>(
  (ref) => NameClip(Supabase.instance.client, ref.watch(jsonCacheProvider)),
);
