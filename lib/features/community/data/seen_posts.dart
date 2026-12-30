import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';

/// The posts the signed-in account has seen on this phone (on screen for
/// about a second), so the Explore feed can put unseen posts first. Kept
/// only on the phone, never sent to the server, per account, cleared on
/// sign-out. Remembers the last [_max] posts.
class SeenPosts {
  SeenPosts(this._cache);

  final JsonCache _cache;
  static const _max = 1000;

  String? _uid; // whose list is loaded
  /// Oldest first, so the oldest are dropped past [_max].
  final List<String> _order = [];
  final Set<String> _ids = {};
  Timer? _saveTimer;
  Future<void>? _loading;

  static String get _currentUid =>
      Supabase.instance.client.auth.currentUser?.id ?? '';

  /// Reads the saved list of the account signed in now (again after a
  /// switch of account). Await before ordering the feed.
  Future<void> ready() {
    final uid = _currentUid;
    if (uid == _uid && _loading != null) return _loading!;
    _saveTimer?.cancel();
    _uid = uid;
    _order.clear();
    _ids.clear();
    return _loading = _load(uid);
  }

  Future<void> _load(String uid) async {
    if (uid.isEmpty) return;
    try {
      final saved = await _cache.read(CacheKeys.seenPosts(uid));
      if (saved is List && uid == _uid) {
        for (final id in saved) {
          if (id is String && _ids.add(id)) _order.add(id);
        }
      }
    } catch (e) {
      logDebug('Seen posts not read: $e');
    }
  }

  bool contains(String postId) => _ids.contains(postId);

  void mark(String postId) {
    final uid = _uid;
    if (uid == null || uid.isEmpty || uid != _currentUid) return;
    if (!_ids.add(postId)) return;
    _order.add(postId);
    while (_order.length > _max) {
      _ids.remove(_order.removeAt(0));
    }
    // Saved in batches while the user scrolls.
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _save);
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    final uid = _uid;
    if (uid == null || uid.isEmpty) return;
    try {
      await _cache.write(CacheKeys.seenPosts(uid), List<String>.of(_order));
    } catch (e) {
      logDebug('Seen posts not saved: $e');
    }
  }

  /// Writes what is pending now (app closing the screen).
  void flush() {
    if (_saveTimer?.isActive ?? false) unawaited(_save());
  }
}

final seenPostsProvider = Provider<SeenPosts>((ref) {
  final seen = SeenPosts(ref.watch(jsonCacheProvider));
  ref.onDispose(seen.flush);
  return seen;
});
