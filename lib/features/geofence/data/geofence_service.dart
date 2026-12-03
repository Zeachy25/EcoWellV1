import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../map/domain/geo_utils.dart';
import '../../map/domain/green_space.dart';

enum GeofenceEventType {
  entered,
  exited,

  /// Back inside the place of the open visit after an [exited] event: the
  /// user only stepped out, the visit goes on.
  returned,
}

/// How hard the GPS works. [precise] near a place or while something needs
/// exact positions (a visit, a Quick Run, directions); [saving] otherwise.
enum GeofencePower { precise, saving }

class GeofenceEvent {
  const GeofenceEvent(this.type, this.space, this.time);
  final GeofenceEventType type;
  final GreenSpace space;

  /// When it happened: the arrival, or the moment the user was first
  /// outside (an exit is only reported a few seconds later).
  final DateTime time;
}

/// Watches the user's position and tells the app when they ENTER a green
/// space (start the check-in) or have LEFT the place of an open visit
/// (finish the visit).
///
/// On Android it runs as a foreground service (a small ongoing notification),
/// so it keeps working while the app is minimized or the screen is off.
class GeofenceService {
  GeofenceService({required this.loadSpaces, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final Future<List<GreenSpace>> Function() loadSpaces;

  /// The current time; tests pass a fake clock to step through dwell times.
  final DateTime Function() _now;

  // ---- tuning ----
  static const _enterTolerance =
      10.0; // only used for places without boundaries
  static const _exitDistance = 10.0; // must be >10m away to count as leaving
  static const _maxAccuracy = 40.0; // ignore GPS readings worse than this (m)
  static const Duration _enterDwell =
      Duration.zero; // immediate on polygon enter
  static const _exitDwell = Duration(seconds: 5); // 5s after leaving

  /// Closer than this to any place: precise GPS. Farther than
  /// [_savingDistance]: battery saving. In between: keep the current mode,
  /// so the GPS does not flip back and forth at the edge.
  static const nearDistance = 500.0;
  static const _savingDistance = 600.0;

  /// How often the green spaces list is reloaded while watching.
  static const _spacesRefresh = Duration(hours: 1);

  final _controller = StreamController<GeofenceEvent>.broadcast();
  Stream<GeofenceEvent> get events => _controller.stream;

  StreamSubscription<Position>? _sub;
  List<GreenSpace> _spaces = const [];
  Timer? _spacesTimer;
  GeofencePower _power = GeofencePower.precise;
  double? _nearestMeters;
  int _preciseHolds = 0;

  GeofencePower get power => _power;

  final Map<String, DateTime> _insideSince = {};
  final Set<String> _triggered = {};
  DateTime? _outsideSince;
  bool _exitEmitted = false;
  String? _activePlaceId;
  String? _manualNavigationPlaceId;

  bool get isRunning => _sub != null;

  /// Starts watching. Returns false when location is off or not allowed.
  Future<bool> start() async {
    if (_sub != null) return true;
    if (!await LocationService.ensurePermission()) return false;

    try {
      _spaces = await loadSpaces();
    } catch (e) {
      logDebug('Geofence: could not load places: $e');
      return false;
    }

    _power = GeofencePower.precise; // until the first fix shows the distance
    _subscribe();
    _spacesTimer = Timer.periodic(_spacesRefresh, (_) => refreshSpaces());
    return true;
  }

  /// Reloads the places (new or changed boundaries) without restarting.
  Future<void> refreshSpaces() async {
    try {
      _spaces = await loadSpaces();
    } catch (e) {
      logDebug('Geofence: could not refresh places: $e');
    }
  }

  /// Replaces the places, e.g. when the app loaded a newer list.
  void updateSpaces(List<GreenSpace> spaces) => _spaces = spaces;

  /// Asks for precise GPS until [releasePrecise]. A Quick Run and the
  /// directions screen hold it: Android shares one position stream between
  /// all listeners, so their accuracy follows the geofence's settings. Call
  /// it BEFORE they start listening.
  void holdPrecise() {
    _preciseHolds++;
    _applyPower();
  }

  void releasePrecise() {
    if (_preciseHolds > 0) _preciseHolds--;
    _applyPower();
  }

  void _subscribe() {
    final precise = _power == GeofencePower.precise;
    _sub =
        Geolocator.getPositionStream(
          locationSettings: AndroidSettings(
            accuracy: precise ? LocationAccuracy.high : LocationAccuracy.medium,
            distanceFilter: precise ? 0 : 50,
            intervalDuration: Duration(seconds: precise ? 5 : 30),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'EcoWell is on',
              notificationText:
                  'Watching for green spaces so your check-in can start when you arrive.',
              enableWakeLock: true,
            ),
          ),
        ).listen(
          _onPosition,
          onError: (Object e) => logDebug('Geofence position error: $e'),
        );
  }

  /// Switches the GPS mode when the situation calls for it.
  void _applyPower() {
    final next = choosePower(
      current: _power,
      nearestMeters: _nearestMeters,
      needsPrecise:
          _preciseHolds > 0 ||
          _activePlaceId != null ||
          _manualNavigationPlaceId != null,
    );
    if (next == _power) return;
    _power = next;
    logDebug('Geofence: GPS mode ${next.name}');
    final sub = _sub;
    if (sub == null) return;
    sub.cancel();
    _subscribe();
  }

  /// The GPS mode for the situation; [nearestMeters] is the distance to the
  /// closest place (null = not known yet).
  static GeofencePower choosePower({
    required GeofencePower current,
    required double? nearestMeters,
    required bool needsPrecise,
  }) {
    if (needsPrecise || nearestMeters == null) return GeofencePower.precise;
    if (nearestMeters <= nearDistance) return GeofencePower.precise;
    if (nearestMeters > _savingDistance) return GeofencePower.saving;
    return current;
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _spacesTimer?.cancel();
    _spacesTimer = null;
    _nearestMeters = null;
    _insideSince.clear();
    _triggered.clear();
    _outsideSince = null;
    _exitEmitted = false;
  }

  /// Tell the service which place has an open visit (null = none).
  void setActivePlace(String? placeId) {
    _activePlaceId = placeId;
    if (placeId != null) _triggered.add(placeId);
    _outsideSince = null;
    _exitEmitted = false;
    _applyPower();
  }

  /// Keeps arrival on the navigation screen when the user explicitly chose
  /// directions from a location's detail page.
  void setManualNavigationTarget(String placeId) {
    _manualNavigationPlaceId = placeId;
    _applyPower();
  }

  bool isManualNavigationTarget(String placeId) =>
      _manualNavigationPlaceId == placeId;

  /// Clears the manual route state. If the user did not start a visit, allow
  /// the geofence to detect a later re-entry.
  void clearManualNavigationTarget(
    String placeId, {
    bool visitStarted = false,
  }) {
    if (_manualNavigationPlaceId != placeId) return;
    _manualNavigationPlaceId = null;
    if (!visitStarted && _activePlaceId == placeId) {
      _activePlaceId = null;
      _outsideSince = null;
      _exitEmitted = false;
    }
    _applyPower();
  }

  /// Call when a visit is finished or cancelled.
  void onVisitClosed() => setActivePlace(null);

  void _onPosition(Position p) {
    if (p.accuracy > _maxAccuracy) return;
    final now = _now();
    double? nearest;

    for (final s in _spaces) {
      final hasBoundary = s.boundary.length >= 3;
      final distance = hasBoundary
          ? (pointInPolygon(p.latitude, p.longitude, s.boundary)
                ? 0.0
                : distanceToPolygonMeters(p.latitude, p.longitude, s.boundary))
          : distanceToGeofence(p, s);
      if (nearest == null || distance < nearest) nearest = distance;

      if (hasBoundary) {
        if (distance == 0) {
          if (_activePlaceId == s.id) _backInside(s, now);

          final readyToTrigger =
              _activePlaceId == null && !_triggered.contains(s.id);
          if (readyToTrigger) {
            _triggered.add(s.id);
            _activePlaceId = s.id;
            _controller.add(GeofenceEvent(GeofenceEventType.entered, s, now));
          }
        } else {
          if (distance > _exitDistance) {
            _insideSince.remove(s.id);
            _triggered.remove(s.id);

            if (_activePlaceId == s.id) {
              _outsideSince ??= now;
              if (!_exitEmitted &&
                  now.difference(_outsideSince!) >= _exitDwell) {
                _exitEmitted = true;
                _controller.add(
                  GeofenceEvent(GeofenceEventType.exited, s, _outsideSince!),
                );
              }
            }
          }
          // Between 0 and _exitDistance: do nothing (hysteresis)
        }
        continue;
      }

      final d = distance;

      if (d <= _enterTolerance) {
        // Inside (or right at the edge)
        final since = _insideSince.putIfAbsent(s.id, () => now);

        if (_activePlaceId == s.id) _backInside(s, now);

        final readyToTrigger =
            _activePlaceId == null &&
            !_triggered.contains(s.id) &&
            now.difference(since) >= _enterDwell;
        if (readyToTrigger) {
          _triggered.add(s.id);
          _activePlaceId = s.id;
          _controller.add(GeofenceEvent(GeofenceEventType.entered, s, since));
        }
      } else if (d > _exitDistance) {
        // Clearly outside
        _insideSince.remove(s.id);
        _triggered.remove(s.id);

        if (_activePlaceId == s.id) {
          _outsideSince ??= now;
          if (!_exitEmitted && now.difference(_outsideSince!) >= _exitDwell) {
            _exitEmitted = true;
            _controller.add(
              GeofenceEvent(GeofenceEventType.exited, s, _outsideSince!),
            );
          }
        }
      }
      // Between the two distances: do nothing (avoids flicker at the edge).
    }

    _nearestMeters = nearest;
    _applyPower();
  }

  /// Inside the open visit's place again. After a reported exit, tells the
  /// app the user came back, so the departure no longer counts.
  void _backInside(GreenSpace s, DateTime now) {
    if (_exitEmitted) {
      _controller.add(GeofenceEvent(GeofenceEventType.returned, s, now));
    }
    _outsideSince = null;
    _exitEmitted = false;
  }

  /// Feeds one GPS fix in, as the position stream would.
  @visibleForTesting
  void handlePositionForTest(Position p) => _onPosition(p);

  void dispose() {
    stop();
    _controller.close();
  }
}
