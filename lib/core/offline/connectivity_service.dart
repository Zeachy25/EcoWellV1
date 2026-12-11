import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config.dart';
import '../logger.dart';

/// Answers one question: does the phone currently have a network?
///
/// Android's network status alone is not trusted for "offline": on some
/// phones it wrongly says "no network" for a while (switching Wi-Fi and
/// mobile data, a VPN, coming back from the background) and may not send
/// another event. So "offline" is confirmed by looking up the Supabase
/// server, the state is checked again when the app comes back, and every
/// 15 seconds while offline.
///
/// The answer drives the short offline notice in the app frame and decides
/// when queued visits can be sent to Supabase. Screens do not need it: they
/// try the network call and fall back to the cache when it fails.
class ConnectivityService {
  ConnectivityService([
    Connectivity? connectivity,
    Future<bool> Function()? reachServer,
  ]) : _connectivity = connectivity ?? Connectivity(),
       _reachServer = reachServer ?? _lookUpServer;

  final Connectivity _connectivity;
  final Future<bool> Function() _reachServer;
  AppLifecycleListener? _lifecycle;
  Timer? _offlineRetry;
  final _controller = StreamController<bool>.broadcast();

  /// Assumed true until the first check says otherwise, so the app does not
  /// flash the offline notice while starting.
  bool _online = true;

  bool get isOnline => _online;

  /// Emits only when the state actually changes.
  Stream<bool> get changes => _controller.stream;

  /// Starts listening. Safe to call once, from the provider.
  Future<void> start() async {
    await refresh();
    if (_closed) return;
    _sub ??= _connectivity.onConnectivityChanged.listen(
      (_) => refresh(),
      onError: (Object e) => logDebug('Connectivity error: $e'),
    );
    // Coming back to the app: check again (no event may have arrived).
    _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(refresh()));
  }

  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _closed = false;

  /// Re-checks the network now. Returns the new state.
  Future<bool> refresh() async {
    final online = await _hasNetwork();
    if (_closed) return online;
    if (online != _online) {
      _online = online;
      _controller.add(online);
    }
    // While offline, keep checking so the app recovers by itself.
    _offlineRetry?.cancel();
    if (!online) {
      _offlineRetry = Timer(const Duration(seconds: 15), () {
        unawaited(refresh());
      });
    }
    return online;
  }

  Future<bool> _hasNetwork() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (results.any((r) => r != ConnectivityResult.none)) return true;
    } catch (e) {
      logDebug('Connectivity check failed: $e');
    }
    // Android says "no network" (or could not say): make sure before
    // telling the user they are offline.
    return _reachServer();
  }

  /// True when the Supabase server's name can be looked up, which needs a
  /// working connection. Quick: gives up after 3 seconds.
  static Future<bool> _lookUpServer() async {
    try {
      final host = Uri.parse(AppConfig.supabaseUrl).host;
      final found = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 3));
      return found.isNotEmpty && found.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _closed = true;
    _sub?.cancel();
    _sub = null;
    _offlineRetry?.cancel();
    _lifecycle?.dispose();
    _lifecycle = null;
    _controller.close();
  }
}

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  final service = ConnectivityService()..start();
  ref.onDispose(service.dispose);
  return service;
});

/// True while the phone has a network. Rebuilds screens that watch it.
final isOnlineProvider = NotifierProvider<IsOnlineNotifier, bool>(
  IsOnlineNotifier.new,
);

class IsOnlineNotifier extends Notifier<bool> {
  @override
  bool build() {
    final service = ref.watch(connectivityServiceProvider);
    final sub = service.changes.listen((online) => state = online);
    ref.onDispose(sub.cancel);
    return service.isOnline;
  }
}
