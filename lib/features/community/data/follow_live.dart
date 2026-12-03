import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';

/// Calls [onChange] when someone follows or unfollows [userId], or when
/// [userId] follows or unfollows someone, so counts can refresh live.
/// Bursts of changes are combined into one call. Stop it with [close].
///
/// Needs supabase/follow_lists.sql (Realtime on the follows table).
class FollowsWatcher {
  FollowsWatcher(this.userId, this.onChange, {SupabaseClient? client})
    : _client = client ?? Supabase.instance.client {
    _start();
  }

  final String userId;
  final VoidCallback onChange;
  final SupabaseClient _client;
  RealtimeChannel? _channel;
  Timer? _debounce;

  void _start() {
    if (userId.isEmpty) return;
    try {
      _channel = _client.channel('follows-$userId')
        // New follows: the server can filter these.
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'follows',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'following_id',
            value: userId,
          ),
          callback: (_) => _changed(),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'follows',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'follower_id',
            value: userId,
          ),
          callback: (_) => _changed(),
        )
        // Unfollows: Realtime cannot filter deletes, so check the old row.
        ..onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'follows',
          callback: (payload) {
            final old = payload.oldRecord;
            if (old['following_id'] == userId ||
                old['follower_id'] == userId) {
              _changed();
            }
          },
        )
        ..subscribe();
    } catch (e) {
      logDebug('Follows live updates unavailable: $e');
    }
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), onChange);
  }

  Future<void> close() async {
    _debounce?.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await _client.removeChannel(channel);
      } catch (e) {
        logDebug('Could not close follows updates: $e');
      }
    }
  }
}
