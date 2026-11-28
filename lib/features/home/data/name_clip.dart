import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/offline/json_cache.dart';

class NameClip {
  NameClip(this._client, this._cache);

  static const _version = 2;
  static const _legacyPeriods = ['morning', 'afternoon', 'evening'];

  final SupabaseClient _client;
  final JsonCache _cache;
  final _inflight = <String, Future<void>>{};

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

  Future<void> ensure(String uid, String fullName) {
    final name = _first(fullName);
    if (name.isEmpty || uid.isEmpty) return Future.value();
    final key = '$uid:$name';
    return _inflight[key] ??= _ensure(uid, name).whenComplete(() {
      _inflight.remove(key);
    });
  }

  Future<void> _ensure(String uid, String name) async {
    try {
      if (await _isCurrent(uid, name)) return;
      final res = await _client.functions
          .invoke('greeting-clip', body: {'name': name})
          .timeout(const Duration(seconds: 20));
      final data = res.data;
      if (res.status != 200 || data is! Uint8List || data.isEmpty) return;
      await (await _file(uid)).writeAsBytes(data, flush: true);
      await _cache.write(CacheKeys.nameClip(uid), {
        'name': name,
        'v': _version,
      });
    } catch (e) {
      debugPrint('Name clip not created: $e');
    }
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
      debugPrint('Legacy greeting cleanup failed: $e');
    }
  }
}

final nameClipProvider = Provider<NameClip>(
  (ref) => NameClip(Supabase.instance.client, ref.watch(jsonCacheProvider)),
);
