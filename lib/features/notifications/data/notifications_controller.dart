import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../domain/app_notification.dart';

/// The Activity list under the bell.
class NotificationsState {
  const NotificationsState({
    this.items = const [],
    this.loading = false,
    this.failed = false,
  });

  /// Newest first.
  final List<AppNotification> items;
  final bool loading;
  final bool failed;

  List<NotificationGroup> get groups => groupNotifications(items);

  /// Unread rows as shown (combined hearts count once).
  int get unreadCount => groups.where((g) => g.unread).length;

  NotificationsState copyWith({
    List<AppNotification>? items,
    bool? loading,
    bool? failed,
  }) => NotificationsState(
    items: items ?? this.items,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
  );
}

/// Loads the signed-in user's notifications (supabase/notifications.sql),
/// keeps them live, and reports new ones on [incoming] for the in-app
/// alert. Follows sign-in and sign-out.
class NotificationsController extends Notifier<NotificationsState> {
  final _incoming = StreamController<NotificationGroup>.broadcast();
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _channel;
  String? _uid;
  Timer? _debounce;
  final Set<String> _pendingAlerts = {};

  SupabaseClient get _client => Supabase.instance.client;

  /// New notifications while the app is open.
  Stream<NotificationGroup> get incoming => _incoming.stream;

  @override
  NotificationsState build() {
    _authSub ??= _client.auth.onAuthStateChange.listen((_) => _userMaybeChanged());
    ref.onDispose(() {
      _authSub?.cancel();
      _authSub = null;
      _debounce?.cancel();
      unawaited(_closeChannel());
      _incoming.close();
    });
    scheduleMicrotask(_userMaybeChanged);
    return const NotificationsState(loading: true);
  }

  void _userMaybeChanged() {
    final uid = _client.auth.currentUser?.id;
    if (uid == _uid && _channel != null) return;
    _uid = uid;
    unawaited(_closeChannel());
    if (uid == null) {
      state = const NotificationsState();
      return;
    }
    state = const NotificationsState(loading: true);
    _listen(uid);
    unawaited(refresh());
  }

  void _listen(String uid) {
    try {
      _channel = _client.channel('notifications-$uid')
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: uid,
          ),
          callback: (payload) {
            final id = payload.newRecord['id'];
            if (id is String) _pendingAlerts.add(id);
            _changed();
          },
        )
        ..subscribe();
    } catch (e) {
      logDebug('Live notifications unavailable: $e');
    }
  }

  Future<void> _closeChannel() async {
    final channel = _channel;
    _channel = null;
    if (channel == null) return;
    try {
      await _client.removeChannel(channel);
    } catch (e) {
      logDebug('Could not close notification updates: $e');
    }
  }

  /// Several hearts at once become one refresh and one alert.
  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () async {
      await refresh();
      if (_pendingAlerts.isEmpty) return;
      final fresh = state.items
          .where((n) => _pendingAlerts.contains(n.id) && n.unread)
          .toList();
      _pendingAlerts.clear();
      if (fresh.isEmpty || _incoming.isClosed) return;
      final group = groupNotifications(fresh).first;
      _incoming.add(group);
    });
  }

  Future<void> refresh() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final res = await _client
          .rpc('get_notifications')
          .timeout(const Duration(seconds: 10));
      if (uid != _uid) return;
      final list = <AppNotification>[
        for (final row in (res as List<dynamic>? ?? const []))
          if (row is Map)
            ?AppNotification.fromJson(Map<String, dynamic>.from(row)),
      ];
      state = NotificationsState(items: list);
    } catch (e) {
      logDebug('Notifications load error: $e');
      if (uid != _uid) return;
      state = state.copyWith(loading: false, failed: true);
    }
  }

  /// Marks [ids] read here at once, then on the server.
  Future<void> markRead(Iterable<String> ids) async {
    final set = ids.toSet();
    final now = DateTime.now();
    final changed = state.items.any((n) => n.unread && set.contains(n.id));
    if (!changed) return;
    state = state.copyWith(
      items: [
        for (final n in state.items)
          set.contains(n.id) && n.unread ? n.copyWith(readAt: now) : n,
      ],
    );
    try {
      await _client
          .from('notifications')
          .update({'read_at': now.toUtc().toIso8601String()})
          .inFilter('id', set.toList())
          .isFilter('read_at', null);
    } catch (e) {
      logDebug('Could not mark notifications read: $e');
    }
  }

  Future<void> markAllRead() =>
      markRead([for (final n in state.items) if (n.unread) n.id]);

  /// After "Follow back" so the button changes without a reload.
  void followedBack(String actorId) {
    state = state.copyWith(
      items: [
        for (final n in state.items)
          n.actorId == actorId ? n.copyWith(iFollow: true) : n,
      ],
    );
  }
}

final notificationsProvider =
    NotifierProvider<NotificationsController, NotificationsState>(
      NotificationsController.new,
    );
