import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../logger.dart';

/// What one user of the GPS needs: how exact, how often, and (Android) the
/// foreground notification that keeps it running with the screen off.
@immutable
class LocationDemand {
  const LocationDemand({
    required this.accuracy,
    required this.interval,
    this.distanceFilter = 0,
    this.notification,
  });

  final LocationAccuracy accuracy;
  final Duration interval;

  /// Metres the phone must move before a new fix (0 = every fix).
  final int distanceFilter;
  final ForegroundNotificationConfig? notification;

  @override
  bool operator ==(Object other) =>
      other is LocationDemand &&
      other.accuracy == accuracy &&
      other.interval == interval &&
      other.distanceFilter == distanceFilter &&
      identical(other.notification, notification);

  @override
  int get hashCode =>
      Object.hash(accuracy, interval, distanceFilter, notification);

  @override
  String toString() =>
      'LocationDemand(${accuracy.name}, ${interval.inMilliseconds} ms, '
      '${distanceFilter}m, notification: ${notification != null})';
}

/// A claim on the GPS from [LocationHub.acquire]. Release it when done.
class LocationLease {
  LocationLease._(this._hub, this._demand, this._onPosition, this._onError);

  final LocationHub _hub;
  LocationDemand _demand;
  final void Function(Position) _onPosition;
  final void Function(Object)? _onError;
  bool _released = false;

  LocationDemand get demand => _demand;
  bool get isReleased => _released;

  /// Changes what this user needs (e.g. the geofence's power mode). The GPS
  /// is only restarted when the combined settings change.
  void update(LocationDemand demand) {
    if (_released || demand == _demand) return;
    _demand = demand;
    _hub._reconfigure();
  }

  void release() {
    if (_released) return;
    _released = true;
    _hub._leases.remove(this);
    _hub._reconfigure();
  }
}

/// The app's one GPS position stream.
///
/// geolocator on Android keeps a single position stream: a second
/// `getPositionStream` call gets the FIRST stream, with the first caller's
/// settings, until every listener has cancelled. So the geofence watcher,
/// directions and Quick Run must not each open their own. They take a
/// [LocationLease] here instead; the hub runs the GPS with the strictest
/// settings any lease needs (most exact, most frequent) and restarts it
/// when that changes. It is the only code that calls `getPositionStream`.
class LocationHub {
  LocationHub({Stream<Position> Function(LocationSettings settings)? open})
    : _open = open ??
          ((settings) =>
              Geolocator.getPositionStream(locationSettings: settings));

  static final LocationHub instance = LocationHub();

  final Stream<Position> Function(LocationSettings settings) _open;
  final List<LocationLease> _leases = [];
  StreamSubscription<Position>? _sub;
  LocationDemand? _running;

  /// The settings the GPS is running with now (null = off).
  LocationDemand? get running => _running;

  /// Starts (or tightens) the GPS for a new user. Fixes go to [onPosition]
  /// until the lease is released.
  LocationLease acquire(
    LocationDemand demand,
    void Function(Position) onPosition, {
    void Function(Object error)? onError,
  }) {
    final lease = LocationLease._(this, demand, onPosition, onError);
    _leases.add(lease);
    _reconfigure();
    return lease;
  }

  /// The settings that satisfy every demand: the most exact accuracy, the
  /// shortest interval and distance filter, and the notification of the
  /// newest lease that has one (a Quick Run's notification replaces the
  /// geofence's while the run lasts). Null when there is no demand.
  @visibleForTesting
  static LocationDemand? combine(List<LocationDemand> demands) {
    if (demands.isEmpty) return null;
    var accuracy = demands.first.accuracy;
    var interval = demands.first.interval;
    var distance = demands.first.distanceFilter;
    ForegroundNotificationConfig? notification;
    for (final d in demands) {
      if (_rank(d.accuracy) > _rank(accuracy)) accuracy = d.accuracy;
      if (d.interval < interval) interval = d.interval;
      if (d.distanceFilter < distance) distance = d.distanceFilter;
      notification = d.notification ?? notification;
    }
    return LocationDemand(
      accuracy: accuracy,
      interval: interval,
      distanceFilter: distance,
      notification: notification,
    );
  }

  /// Higher = more exact. `reduced` (approximate location) is the least.
  static int _rank(LocationAccuracy a) => switch (a) {
    LocationAccuracy.reduced => 0,
    LocationAccuracy.lowest => 1,
    LocationAccuracy.low => 2,
    LocationAccuracy.medium => 3,
    LocationAccuracy.high => 4,
    LocationAccuracy.best => 5,
    LocationAccuracy.bestForNavigation => 6,
  };

  void _reconfigure() {
    final next = combine([for (final l in _leases) l.demand]);
    if (next == _running && (_sub != null || next == null)) return;

    // Cancel first: with no listener left, geolocator forgets its stream,
    // so the next call really uses the new settings.
    unawaited(_sub?.cancel());
    _sub = null;
    _running = next;
    if (next == null) {
      logDebug('LocationHub: GPS off');
      return;
    }
    logDebug('LocationHub: GPS $next');
    _sub = _open(_settingsFor(next)).listen(
      (p) {
        for (final lease in List.of(_leases)) {
          if (!lease._released) lease._onPosition(p);
        }
      },
      onError: (Object e) {
        logDebug('LocationHub: position error: $e');
        for (final lease in List.of(_leases)) {
          if (!lease._released) lease._onError?.call(e);
        }
      },
      onDone: () {
        // The platform closed the stream (e.g. location turned off): open
        // it again on the next change instead of keeping a dead one.
        _sub = null;
        _running = null;
      },
    );
  }

  static LocationSettings _settingsFor(LocationDemand d) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: d.accuracy,
        distanceFilter: d.distanceFilter,
        intervalDuration: d.interval,
        foregroundNotificationConfig: d.notification,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: d.accuracy,
        distanceFilter: d.distanceFilter,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: d.notification != null,
      );
    }
    return LocationSettings(
      accuracy: d.accuracy,
      distanceFilter: d.distanceFilter,
    );
  }
}
