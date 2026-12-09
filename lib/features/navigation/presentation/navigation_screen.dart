import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/logger.dart';
import '../../../core/services/arrival_alert.dart';
import '../../../core/services/location_hub.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/heading.dart';
import '../../../core/utils/motion.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../../shared/widgets/user_puck.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../geofence/data/geofence_service.dart';
import '../../map/domain/geo_utils.dart';
import '../../map/domain/green_space.dart';
import '../data/google_routes_service.dart';
import '../domain/route_dot.dart';
import '../domain/route_models.dart';
import '../domain/route_progress.dart';

part 'navigation_panels.dart';

/// In-app directions (Google Routes, through the `route` Edge Function):
/// a preview with walk / bike times, then the route line from your dot, the
/// next turn, live position, automatic re-routing, a steps list and an
/// arrival card that offers "Start visit".
class NavigationScreen extends ConsumerStatefulWidget {
  const NavigationScreen({
    super.key,
    required this.space,
    this.manualCheckIn = false,
  });

  final GreenSpace space;
  final bool manualCheckIn;

  @override
  ConsumerState<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends ConsumerState<NavigationScreen>
    with TickerProviderStateMixin {
  final _service = GoogleRoutesService();

  static const _maxAccuracyMeters = 30.0;
  static const _offRouteMeters = 40.0;

  /// Before "Start directions": fetch the route again from here when the
  /// person is this far from it.
  static const _previewOffRouteMeters = 25.0;
  static const _destinationReviewGapMeters = 50.0;
  static const _rerouteCooldown = Duration(seconds: 10);
  /// Fixes worse than this are ignored. Up to it the dot still follows
  /// (with a big accuracy circle, like Google Maps) instead of freezing
  /// under trees or indoors.
  static const _streamMaxAccuracyMeters = 100.0;

  /// Rerouting only trusts fixes at least this good.
  static const _rerouteMaxAccuracyMeters = 50.0;

  /// Arrival is decided exactly like the geofence service decides "entered"
  /// (same boundary test, same accuracy limit, no waiting), so the two can
  /// never disagree.
  static const _geofenceMaxAccuracyMeters = 40.0;
  static const _noBoundaryEnterMeters = 10.0;
  static const _userDotLogicalSize = puckDotSize;
  static const _userDotBorderWidth = puckBorder;
  static const _coneRadiusLogical = puckConeRadius;

  GoogleMapController? _map;
  BitmapDescriptor? _userDotIcon;
  Future<void>? _userDotIconFuture;
  LocationLease? _lease;
  late final GeofenceService _geofence;

  // ---- compass (the cone shows where the phone points) -----------------
  StreamSubscription<CompassEvent>? _compassSub;

  // ---- accelerometer (is the phone carried by someone walking?) ----------
  // Indoors a phone can report +-4 m and drift 10 m with no speed, which
  // GPS alone cannot tell from slow walking; the accelerometer can.
  StreamSubscription<AccelerometerEvent>? _accelSub;
  final _stillness = StillnessDetector();

  // Map redraws only when the marker visibly changed (each marker update
  // makes the map decode its bitmap again).
  LatLng? _drawnDot;
  double _drawnHeading = 0;
  DateTime _lastCameraCall = DateTime.fromMillisecondsSinceEpoch(0);
  double? _compass; // degrees from north, latest raw reading
  double? _compassAccuracy; // +- degrees; null = needs calibration
  DateTime? _compassAt;
  double _coneHalf = 35; // degrees, drawn by the overlay puck

  /// Cone bitmaps for the map marker, by half-angle (the marker is used
  /// when the camera is not following; the overlay puck otherwise).
  final Map<int, BitmapDescriptor> _coneIcons = {};
  static const _coneIconAngles = [20, 30, 45, 60];

  /// The map (marker, accuracy circle) is rebuilt at most this often; the
  /// overlay puck moves every frame.
  static const _mapRedrawEvery = Duration(milliseconds: 100);
  final _mapTick = ValueNotifier<int>(0);
  DateTime _lastMapTick = DateTime.fromMillisecondsSinceEpoch(0);

  /// While following, the puck is drawn over the map at the camera target,
  /// so it cannot shake. Not right after an animated camera move (the map
  /// is still flying to the dot).
  DateTime _puckAllowedFrom = DateTime.fromMillisecondsSinceEpoch(0);
  bool _puckShown = false;
  LatLng? _lastCameraTarget;

  /// Where the current route was asked for from.
  LatLng? _routeFrom;

  // ---- the blue dot --------------------------------------------------
  // Where the dot goes is decided by RouteDot (domain/route_dot.dart, with
  // simulated-GPS tests), the way Google Maps does it: it shows the phone's
  // location, rests while the person stands, glides between fixes, and
  // sits on the route line after "Start directions". Every frame the ticker
  // asks it for the drawn position and the accuracy circle.
  late final Ticker _ticker;
  final _dotTick = ValueNotifier<int>(0);
  Duration _lastTickElapsed = Duration.zero;
  LatLng _renderDot = const LatLng(0, 0);
  RouteDot? _routeDot;

  /// Following the route line (true) or the real position (false).
  bool get _dotOnRoute => _routeDot?.onRoute ?? true;

  double? _gpsHeading;
  double _dotHeading = 0; // where the cone points (degrees from north)
  bool _headingKnown = false;
  double _drawnCircle = 0; // accuracy circle radius last sent to the map
  DateTime _lastOwnCameraMove = DateTime.fromMillisecondsSinceEpoch(0);
  double _cameraBearing = 0;

  // Cached so the 60 fps dot animation does not rebuild the route line.
  Object? _polyKey;
  Set<Polyline> _polyCache = const <Polyline>{};
  LatLng? _polyDot;
  bool _dotInitialized = false;
  int _cameraUpdates = 0;

  RouteInfo? _route;
  RouteProgress? _progress;

  /// Walking or cycling; the preview lets the person switch.
  TravelMode _mode = TravelMode.walking;

  /// Routes already fetched in the preview, so switching back is free.
  final Map<TravelMode, RouteInfo> _routesByMode = {};

  /// False while the preview shows; true after "Start directions".
  bool _started = false;

  /// Meters left when directions started (for "x% of the way").
  double? _tripMeters;
  Position? _pos;
  LatLng? _displayGps;
  /// Set when the person drags the pin; otherwise the place's own point.
  LatLng? _destination;

  bool _destinationConfirmed = false;
  bool _destinationNeedsReview = false;
  int _offRouteFixes = 0;

  String? _error;
  bool _loading = true;
  bool _rerouting = false;
  bool _arrived = false;

  /// The camera follows the dot only after "Start directions".
  bool _following = false;
  double _bearing = 0;
  DateTime? _lastReroute;
  bool _visitStartedFromArrival = false;

  LatLng get _dest =>
      _destination ?? LatLng(widget.space.lat, widget.space.lng);

  LatLng get _animatedDot => _renderDot;

  @override
  void initState() {
    super.initState();

    _renderDot = LatLng(widget.space.lat, widget.space.lng);
    _ticker = createTicker(_onTick)..start();

    // Keeps arrival detection precise while directions are open.
    _geofence = ref.read(geofenceServiceProvider)..holdPrecise();
    if (widget.manualCheckIn) {
      _geofence.setManualNavigationTarget(widget.space.id);
    }
    _compassSub = FlutterCompass.events?.listen(
      _onCompass,
      onError: (Object e) => logDebug('Compass error: $e'),
    );
    // ~50 samples a second, raw (the detector removes gravity itself: the
    // ready-made gravity-free sensor sends only zeros on some phones). No
    // permission needed.
    _accelSub =
        accelerometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        ).listen(
          (e) => _stillness.addWithGravity(e.x, e.y, e.z, DateTime.now()),
          onError: (Object e) => logDebug('Accelerometer error: $e'),
          cancelOnError: true, // no sensor: stays "unknown"
        );
    _begin();
  }

  void _onCompass(CompassEvent e) {
    final h = e.heading;
    if (h == null || !h.isFinite) return; // no compass sensor
    _compass = h;
    _compassAccuracy = e.accuracy;
    _compassAt = DateTime.now();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_userDotIconFuture != null) return;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    _userDotIconFuture = Future.wait([
      _createUserDotIcon(dpr),
      for (final a in _coneIconAngles) _createUserConeIcon(dpr, a.toDouble()),
    ]).then((icons) {
      if (!mounted) return;
      setState(() {
        _userDotIcon = icons[0];
        for (var i = 0; i < _coneIconAngles.length; i++) {
          _coneIcons[_coneIconAngles[i]] = icons[i + 1];
        }
      });
    });
  }

  /// The marker bitmap closest to the current cone width.
  BitmapDescriptor? get _coneIcon {
    BitmapDescriptor? best;
    var bestGap = double.infinity;
    for (final e in _coneIcons.entries) {
      final gap = (e.key - _coneHalf).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = e.value;
      }
    }
    return best;
  }

  Future<BitmapDescriptor> _createUserDotIcon(double dpr) async {
    final pixelSize = _userDotLogicalSize * dpr;
    final radius = (_userDotLogicalSize / 2 - _userDotBorderWidth / 2) * dpr;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final center = ui.Offset(pixelSize / 2, pixelSize / 2);

    final fill = ui.Paint()
      ..style = ui.PaintingStyle.fill
      ..color = const ui.Color(0xFF1A73E8);
    final border = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..color = const ui.Color(0xFFFFFFFF)
      ..strokeWidth = _userDotBorderWidth * dpr;

    canvas.drawCircle(center, radius, fill);
    canvas.drawCircle(center, radius, border);

    final image = await recorder.endRecording().toImage(
      pixelSize.round(),
      pixelSize.round(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    return BitmapDescriptor.bytes(
      byteData!.buffer.asUint8List(),
      imagePixelRatio: dpr,
    );
  }

  /// The dot with a Google-style direction cone. It is drawn pointing
  /// straight up (north); the marker's rotation turns it to the heading, and
  /// the dot sits exactly in the middle of the image so it stays on the route.
  Future<BitmapDescriptor> _createUserConeIcon(
    double dpr,
    double halfDeg,
  ) async {
    const r = _coneRadiusLogical;
    final size = (r * 2 * dpr).round();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(dpr);
    paintUserPuck(canvas, const ui.Offset(r, r), halfDeg: halfDeg);

    final image = await recorder.endRecording().toImage(size, size);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    return BitmapDescriptor.bytes(
      byteData!.buffer.asUint8List(),
      imagePixelRatio: dpr,
    );
  }

  @override
  void dispose() {
    if (widget.manualCheckIn) {
      _geofence.clearManualNavigationTarget(
        widget.space.id,
        visitStarted: _visitStartedFromArrival,
      );
    }
    // Release the GPS lease first, so the hub goes straight back to the
    // geofence's own (slower) settings.
    _lease?.release();
    _lease = null;
    _compassSub?.cancel();
    _accelSub?.cancel();
    _geofence.releasePrecise();
    _ticker.dispose();
    _dotTick.dispose();
    _mapTick.dispose();
    _map?.dispose();
    super.dispose();
  }

  /// Opens the visit. When the visit screen closes (finished, cancelled or
  /// left with Back), directions close too: staying here showed "Start
  /// visit" again, and tapping it asked the arrival questions a second time.
  Future<void> _startVisit() async {
    _visitStartedFromArrival = true;
    await context.push<void>('/visit', extra: widget.space);
    if (mounted && context.canPop()) context.pop();
  }

  bool _isUsablePosition(Position p, {double max = _maxAccuracyMeters}) {
    return p.latitude.isFinite &&
        p.longitude.isFinite &&
        p.accuracy.isFinite &&
        p.accuracy <= max;
  }

  LatLng _rawLatLng(Position p) => LatLng(p.latitude, p.longitude);

  bool get _showAccuracyCircle {
    final dot = _routeDot;
    if (dot == null) return false;
    return !dot.snapped || dot.drawnAccuracy > 25;
  }

  Future<Position?> _readUsablePosition() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final pos = await LocationService.currentPosition();
      if (!mounted) return null;
      if (pos != null && _isUsablePosition(pos)) return pos;
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    return null;
  }

  /// The geofence service's "entered" rule: inside the place's boundary
  /// (no tolerance), or within 10 m of the circle for a place without one.
  /// Leaving is handled by the same service, so entering and leaving use one
  /// definition of "the place".
  bool _enteredGeofence(Position p) {
    if (p.accuracy > _geofenceMaxAccuracyMeters) return false;
    final d = distanceToGeofence(p, widget.space);
    return widget.space.boundary.length >= 3
        ? d == 0
        : d <= _noBoundaryEnterMeters;
  }

  double _endGap(RouteInfo route) {
    if (route.points.isEmpty) return double.infinity;
    final end = route.points.last;
    return Geolocator.distanceBetween(
      end.latitude,
      end.longitude,
      _dest.latitude,
      _dest.longitude,
    );
  }

  void _setDotInitial(LatLng point) {
    if (!mounted) return;
    _dotInitialized = true;
    _renderDot = point;
    _dotTick.value++;
    _redrawMapSoon(DateTime.now(), force: true);
  }

  /// Runs every frame: moves the drawn dot (RouteDot decides where) and
  /// turns the cone.
  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _lastTickElapsed).inMicroseconds / 1e6)
        .clamp(0.0, 0.1)
        .toDouble();
    _lastTickElapsed = elapsed;
    if (!mounted || !_dotInitialized || dt <= 0) return;

    final route = _route;
    final now = DateTime.now();
    final routeDot = _routeDot;
    final dotMoved = routeDot != null && routeDot.tick(dt, now);
    final next = routeDot?.dot ?? _renderDot;
    // Where the cone points: the compass (where the phone faces) when it has
    // a recent reading, otherwise the route direction while on the route,
    // otherwise the GPS travel direction. It turns the short way, smoothly,
    // and keeps its last direction when nothing new is known.
    final prog = _progress;
    final double? routeBearing =
        (_dotOnRoute && route != null && prog != null && route.points.length >= 2)
        ? _routeBearing(route, prog)
        : null;
    final compassAt = _compassAt;
    final compassAge = compassAt == null ? null : now.difference(compassAt);
    final fromCompass =
        _compass != null && compassAge != null && compassAge <= compassMaxAge;
    final wantedHeading = coneHeading(
      compass: _compass,
      compassAge: compassAge,
      routeBearing: routeBearing,
      gpsCourse: _gpsHeading,
    );
    final wantedHalf = coneHalfAngle(
      fromCompass: fromCompass,
      accuracyDegrees: _compassAccuracy,
    );
    var headingMoved = 0.0;
    if (wantedHeading != null) {
      if (!_headingKnown) {
        _headingKnown = true;
        _dotHeading = wantedHeading;
        _coneHalf = wantedHalf;
        headingMoved = 1;
      } else {
        // Turning the phone should show at once; route corners more calmly.
        final h = smoothHeading(
          _dotHeading,
          wantedHeading,
          dt,
          fromCompass ? 0.15 : 0.25,
        );
        headingMoved = shortestTurn(_dotHeading, h).abs();
        _dotHeading = h;
        final widen = (wantedHalf - _coneHalf) * (1 - math.exp(-dt / 0.5));
        _coneHalf += widen;
        headingMoved = math.max(headingMoved, widen.abs());
      }
    }

    if (dotMoved) _renderDot = next;
    if (dotMoved || headingMoved >= 0.1) {
      _dotTick.value++; // the overlay puck: cheap, every frame
      if (_markerChangedVisibly()) _redrawMapSoon(now);
    }
    _updatePuckMode(now);
    if (_following) _followAnimatedDot(_renderDot);
  }

  /// True when the map marker would look different: moved 0.3 m or more,
  /// or turned 3 degrees or more since it was last drawn. Compass jitter
  /// alone used to resend the marker ~10 times a second, and the map
  /// decodes its bitmap on every update (seen as dropped frames).
  bool _markerChangedVisibly() {
    final drawn = _drawnDot;
    if (drawn == null) return true;
    final circle = _routeDot?.drawnAccuracy ?? 0;
    if ((circle - _drawnCircle).abs() >= 0.5) return true;
    final moved = Geolocator.distanceBetween(
      drawn.latitude,
      drawn.longitude,
      _renderDot.latitude,
      _renderDot.longitude,
    );
    return moved >= 0.3 || shortestTurn(_drawnHeading, _dotHeading).abs() >= 3;
  }

  /// Rebuilds the map (marker, accuracy circle) at most every
  /// [_mapRedrawEvery]; every frame would flood the platform channel.
  void _redrawMapSoon(DateTime now, {bool force = false}) {
    if (!force && now.difference(_lastMapTick) < _mapRedrawEvery) return;
    _lastMapTick = now;
    _drawnDot = _renderDot;
    _drawnHeading = _dotHeading;
    _drawnCircle = _routeDot?.drawnAccuracy ?? 0;
    _mapTick.value++;
  }

  /// Overlay puck while the camera follows; map marker otherwise.
  void _updatePuckMode(DateTime now) {
    final show =
        _following &&
        _started &&
        !_arrived &&
        _dotInitialized &&
        !now.isBefore(_puckAllowedFrom);
    if (show == _puckShown) return;
    _puckShown = show;
    _dotTick.value++;
    _redrawMapSoon(now, force: true); // hide or show the marker now
  }

  /// A finger touched the map: free mode until "Re-center".
  void _stopFollowing() {
    if (!_following) return;
    setState(() => _following = false);
    _updatePuckMode(DateTime.now());
  }

  /// The overlay puck is drawn in the middle of the map on the assumption
  /// that the camera sits on the dot. If the camera is somewhere else (a
  /// gesture, an animation, a zoom), show the real map marker instead, so
  /// the dot is never drawn in the wrong place.
  void _checkPuckMatchesCamera(CameraPosition camera) {
    if (!_puckShown) return;
    final target = _lastCameraTarget ?? _renderDot;
    final away = Geolocator.distanceBetween(
      camera.target.latitude,
      camera.target.longitude,
      target.latitude,
      target.longitude,
    );
    if (away < 5 && (camera.zoom - 18).abs() < 0.3) return;
    final now = DateTime.now();
    _puckAllowedFrom = now.add(const Duration(milliseconds: 800));
    _updatePuckMode(now);
  }

  /// Metres still to walk. Off the route this includes the way back to it
  /// (the dashed line), so the banner does not say 19 m when the place is
  /// 45 m away.
  double _remainingMeters(RouteProgress progress) =>
      progress.remainingMeters +
      (_dotOnRoute ? 0 : progress.offRouteMeters);

  // ---- loading the first route ----------------------------------------

  Future<void> _begin() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final pos = await _readUsablePosition();
    if (!mounted) return;
    if (pos == null) {
      setState(() {
        _loading = false;
        _error =
            'Could not get an accurate GPS fix. Try again outdoors or near a window.';
      });
      return;
    }

    final raw = _rawLatLng(pos);
    setState(() {
      _pos = pos;
      _displayGps = raw;
    });

    if (_enteredGeofence(pos)) {
      setState(() {
        _loading = false;
        _arrived = true;
      });
      return;
    }

    await _loadRoute(origin: raw, initial: true);
  }

  Future<void> _loadRoute({
    required LatLng origin,
    required bool initial,
  }) async {
    _routeFrom = origin;
    final mode = _mode;
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _rerouting = true);
    }

    try {
      final route = await _service.route(from: origin, to: _dest, mode: mode);
      if (!mounted) return;

      _applyRoute(route, origin);
      if (!_started) _routesByMode[mode] = route;

      if (initial) {
        final routeDot = _routeDot;
        if (routeDot != null) _setDotInitial(routeDot.dot);
        setState(() => _loading = false);
        _listen();
      } else {
        setState(() => _rerouting = false);
      }
      if (!_started) unawaited(_fitRoute());
    } on RoutingException catch (e) {
      if (!mounted) return;
      if (initial) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      } else {
        setState(() => _rerouting = false);
      }
    } catch (e) {
      logDebug('Navigation route error: $e');
      if (!mounted) return;
      if (initial) {
        setState(() {
          _loading = false;
          _error = 'Could not get directions right now.';
        });
      } else {
        setState(() => _rerouting = false);
      }
    }
  }

  void _applyRoute(RouteInfo route, LatLng origin) {
    final display = _displayGps ?? origin;
    final gap = _endGap(route);

    // The first route creates the dot (on the line only when close to it);
    // a later one (reroute, other mode, moved pin) restarts it on the new
    // line from the current position.
    final existing = _routeDot;
    final RouteDot routeDot;
    if (existing == null) {
      routeDot = RouteDot(
        route: route,
        position: display,
        accuracy: _pos?.accuracy ?? 0,
        now: DateTime.now(),
      )..predict = _started;
      _routeDot = routeDot;
    } else {
      routeDot = existing..setRoute(route);
    }
    setState(() {
      _route = route;
      _progress = routeDot.progress;
      _destinationNeedsReview =
          !_destinationConfirmed && gap > _destinationReviewGapMeters;
    });
  }

  /// Fallback when in-app directions cannot be fetched (no connection,
  /// routing quota, ...): hand the trip to the Google Maps app.
  Future<void> _openInGoogleMaps() async {
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${_dest.latitude},${_dest.longitude}',
      'travelmode': 'walking',
    });
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      logDebug('Open in Google Maps failed: $e');
    }
  }

  // ---- live position ----------------------------------------------------

  /// A fix every second, as exact as the phone can give.
  static const _gpsDemand = LocationDemand(
    accuracy: LocationAccuracy.bestForNavigation,
    interval: Duration(seconds: 1),
  );

  void _listen() {
    _lease?.release();
    _lease = LocationHub.instance.acquire(
      _gpsDemand,
      _onPosition,
      onError: (e) => logDebug('Position stream error: $e'),
    );
  }

  void _onPosition(Position p) {
    final route = _route;
    if (route == null ||
        _arrived ||
        !_isUsablePosition(p, max: _streamMaxAccuracyMeters)) {
      return;
    }

    final raw = _rawLatLng(p);
    final routeDot = _routeDot;
    if (routeDot == null) return;

    // RouteDot smooths the fix, decides moving / standing and on / off the
    // route, and corrects its estimate (see route_dot.dart). Walking: the
    // accelerometer can overrule the GPS ("the phone is still"). Not for
    // cycling, where a mounted phone can be still while riding.
    final now = DateTime.now();
    routeDot
      ..deviceStill = _mode == TravelMode.walking
          ? _stillness.stillAt(now)
          : null
      ..onFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracy: p.accuracy,
        reportedSpeed: p.speed,
        speedAccuracy: p.speedAccuracy,
        now: now,
      );
    final off = routeDot.offRouteMeters;
    // Travel direction: the smoothed velocity once clearly moving (steadier
    // than one fix's heading), else the phone's heading when it has one.
    final course = routeDot.course;
    if (course != null) {
      _gpsHeading = course;
    } else if (p.speed > 1 && p.heading >= 0) {
      _gpsHeading = p.heading;
    }

    // Banner, remaining distance and the route line follow the dot's own
    // position on the route, not the raw GPS projection.
    final progress = routeDot.progress;
    // Entering the geofence triggers arrival at once, like the service does.
    final arrived = _enteredGeofence(p);
    if (arrived) {
      logDebug('Entered geofence: acc=${p.accuracy.toStringAsFixed(0)}m');
    }

    logDebug('GPS fix: acc=${p.accuracy.toStringAsFixed(0)}m '
        'speed=${p.speed.toStringAsFixed(1)} '
        'filtered=${routeDot.filteredSpeed.toStringAsFixed(1)} '
        'moving=${routeDot.moving} still=${routeDot.deviceStill} '
        'spAcc=${p.speedAccuracy.toStringAsFixed(1)} '
        'off=${off.toStringAsFixed(0)}m onRoute=$_dotOnRoute');

    setState(() {
      _pos = p;
      _displayGps = raw;
      _progress = progress;
      _arrived = arrived;
    });

    if (arrived) {
      // A chime and two buzzes, so the person notices without looking.
      unawaited(ArrivalAlert.play());
      // Stop listening. No more fixes come, so the dot must not keep
      // moving at the last speed.
      routeDot.freeze();
      _lease?.release();
      _lease = null;
      return;
    }

    // In the preview a smaller gap is enough: the route should start where
    // the person is now, not where the first fix was (the long dashed line
    // to a route starting 30 m away).
    // Only when the person really moved since that route was asked for:
    // inside a building the route may always start on the nearest road.
    final limit = _started ? _offRouteMeters : _previewOffRouteMeters;
    final from = _routeFrom;
    final movedSinceRoute =
        _started ||
        from == null ||
        Geolocator.distanceBetween(
              from.latitude,
              from.longitude,
              p.latitude,
              p.longitude,
            ) >
            _previewOffRouteMeters;
    if (p.accuracy <= _rerouteMaxAccuracyMeters &&
        movedSinceRoute &&
        off > math.max(limit, p.accuracy * 2)) {
      _offRouteFixes++;
      if (_offRouteFixes >= 3) _maybeReroute(p);
    } else {
      _offRouteFixes = 0;
    }
  }

  /// Direction of the route line at the snapped point. Smoother and more
  /// reliable than the GPS heading when walking slowly.
  double _routeBearing(RouteInfo route, RouteProgress progress) {
    final pts = route.points;
    if (pts.length < 2) return _bearing;
    var i = progress.snap.segmentIndex.clamp(0, pts.length - 2);
    // Look a little ahead so the camera turns before the corner.
    var ahead = i;
    var meters = 0.0;
    while (ahead < pts.length - 2 && meters < 15) {
      meters += route.cumulative[ahead + 1] - route.cumulative[ahead];
      ahead++;
    }
    return Geolocator.bearingBetween(
      pts[i].latitude,
      pts[i].longitude,
      pts[ahead + 1].latitude,
      pts[ahead + 1].longitude,
    );
  }

  LatLng _currentDotPoint() => _animatedDot;

  Future<void> _runCameraUpdate(
    Future<void> Function(GoogleMapController controller) update,
  ) async {
    final c = _map;
    if (c == null) return;

    _cameraUpdates++;
    _lastOwnCameraMove = DateTime.now();
    try {
      await update(c);
    } catch (_) {
      // The map may be closing; ignore.
    } finally {
      _cameraUpdates--;
      if (_cameraUpdates == 0 && mounted) {
      }
    }
  }

  Future<void> _followCamera(LatLng target) {
    // The map is flying to the dot: show the marker, not the overlay puck,
    // until it gets there.
    _puckAllowedFrom = DateTime.now().add(const Duration(milliseconds: 1200));
    _lastCameraTarget = null;
    return _runCameraUpdate((c) {
      return c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 18, bearing: _bearing, tilt: 40),
        ),
      );
    });
  }

  /// Called every animation frame: moves position and rotation together in
  /// one camera call. The map turns with the route (calm), not with the
  /// compass; the cone shows where the phone points. Skipped when neither
  /// the dot nor the bearing changed, so a still dot sends no camera calls.
  void _followAnimatedDot(LatLng target) {
    final route = _route;
    final progress = _progress;
    final wanted = (_dotOnRoute && route != null && progress != null)
        ? _routeBearing(route, progress)
        : (_gpsHeading ?? _cameraBearing);
    // Turn the shortest way, a little each frame (no spinning at corners).
    final step = shortestTurn(_cameraBearing, wanted) * 0.08;
    // Nothing worth a camera move: less than 5 cm and a tiny turn. Every
    // move makes the map draw a frame.
    final last = _lastCameraTarget;
    final shift = last == null
        ? double.infinity
        : Geolocator.distanceBetween(
            last.latitude,
            last.longitude,
            target.latitude,
            target.longitude,
          );
    if (shift < 0.05 && step.abs() < 0.05) return;
    // At most 20 camera moves a second: more only queues frames in the
    // map's surface (seen as "acquired max frames" in the phone log).
    final now = DateTime.now();
    if (now.difference(_lastCameraCall) < const Duration(milliseconds: 50)) {
      return;
    }
    _lastCameraCall = now;
    _lastCameraTarget = target;
    _cameraBearing = normalizeDegrees(_cameraBearing + step);
    _bearing = _cameraBearing;

    _runCameraUpdate(
      (c) => c.moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: 18,
            bearing: _cameraBearing,
            tilt: 40,
          ),
        ),
      ),
    );
  }

  /// Asks for a new route when the raw GPS position leaves the current one
  /// (at most once every 10 seconds, after 3 consecutive off-route fixes).
  Future<void> _maybeReroute(Position p) async {
    if (_rerouting) return;
    final last = _lastReroute;
    if (last != null && DateTime.now().difference(last) < _rerouteCooldown) {
      return;
    }

    _lastReroute = DateTime.now();
    _routeFrom = _rawLatLng(p);
    setState(() => _rerouting = true);

    try {
      final route = await _service.route(
        from: _rawLatLng(p),
        to: _dest,
        mode: _mode,
      );
      if (!mounted) return;
      _applyRoute(route, _rawLatLng(p));
      if (!_started) _routesByMode[_mode] = route;
    } catch (e) {
      logDebug('Reroute failed: $e');
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  void _confirmDestination() {
    setState(() {
      _destinationConfirmed = true;
      _destinationNeedsReview = false;
    });
  }

  Future<void> _onDestinationDragEnd(LatLng point) async {
    final origin = _pos == null ? point : _rawLatLng(_pos!);
    setState(() {
      _destination = point;
      _destinationConfirmed = false;
      _destinationNeedsReview = true;
    });
    _routesByMode.clear(); // they led to the old pin
    await _loadRoute(origin: origin, initial: false);
  }

  // ---- preview and steps --------------------------------------------------

  /// Leaves the preview: the camera follows the dot from now on.
  void _startDirections() {
    final progress = _progress;
    // From now on the dot is carried forward between fixes while walking
    // (in the preview it only shows where the person is).
    _routeDot?.predict = true;
    setState(() {
      _started = true;
      _following = true;
      _tripMeters = progress == null
          ? _route?.polylineLength
          : _remainingMeters(progress);
    });
    final route = _route;
    if (route != null && progress != null) {
      _cameraBearing = _routeBearing(route, progress);
      _bearing = _cameraBearing;
    }
    unawaited(_followCamera(_currentDotPoint()));
  }

  /// Preview only: shows the route for walking or cycling. A route already
  /// fetched for that mode is reused, so switching back costs nothing.
  Future<void> _switchMode(TravelMode mode) async {
    if (mode == _mode || _started || _rerouting) return;
    final previous = _mode;
    setState(() => _mode = mode);
    final cached = _routesByMode[mode];
    final origin = _displayGps ?? (_pos == null ? null : _rawLatLng(_pos!));
    if (origin == null) return;
    if (cached != null) {
      _applyRoute(cached, origin);
      unawaited(_fitRoute());
      return;
    }
    await _loadRoute(origin: origin, initial: false);
    // No route for this mode: keep the one that works.
    if (!mounted || _routesByMode[mode] != null) return;
    setState(() => _mode = previous);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          mode == TravelMode.cycling
              ? 'No cycling route was found. Showing the walking route.'
              : 'No walking route was found.',
        ),
      ),
    );
  }

  /// Preview camera: the whole route and the destination on screen.
  Future<void> _fitRoute() async {
    final route = _route;
    if (route == null || route.points.isEmpty) return;
    final all = [...route.points, _dest, ?_displayGps];
    var south = all.first.latitude, north = south;
    var west = all.first.longitude, east = west;
    for (final p in all) {
      if (p.latitude < south) south = p.latitude;
      if (p.latitude > north) north = p.latitude;
      if (p.longitude < west) west = p.longitude;
      if (p.longitude > east) east = p.longitude;
    }
    await _runCameraUpdate(
      (c) => c.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(south, west),
            northeast: LatLng(north, east),
          ),
          48,
        ),
      ),
    );
  }

  /// Index of the next maneuver (the one the banner shows), or -1.
  int _nextStepIndex(RouteInfo route, RouteProgress progress) {
    final steps = route.steps;
    if (steps.isEmpty) return -1;
    final current = progress.stepIndex.clamp(0, steps.length - 1);
    return current + 1 < steps.length ? current + 1 : -1;
  }

  void _showSteps(RouteInfo route) {
    final progress = _progress;
    if (progress == null) return;
    showEcoSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _StepsSheet(
        steps: route.steps,
        activeIndex: _started ? _nextStepIndex(route, progress) : 0,
        remainingTime: formatDuration(_remainingSeconds(route, progress)),
        remainingDistance: formatDistance(_remainingMeters(progress)),
      ),
    );
  }

  double _remainingSeconds(RouteInfo route, RouteProgress progress) =>
      route.distanceMeters <= 0
      ? 0.0
      : route.durationSeconds *
            (_remainingMeters(progress) / route.distanceMeters);

  // ---- UI ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final route = _route;
    final showMap = !_loading && _error == null && (route != null || _arrived);
    return Scaffold(
      backgroundColor: context.eco.background,
      // The map screens float their own controls over the map.
      appBar: showMap
          ? null
          : AppBar(
              title: Text(
                'Directions to ${widget.space.name}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Finding the best way...'),
          ],
        ),
      );
    }
    if (_error != null) {
      return _ErrorView(
        message: _error!,
        onRetry: _begin,
        onClose: () => context.pop(),
        onOpenExternal: _openInGoogleMaps,
      );
    }
    final route = _route;
    if (route == null && !_arrived) return const SizedBox.shrink();
    return _buildMapView(route);
  }

  Set<Polyline> _cachedPolylines(RouteInfo route, LatLng dot) {
    final key = Object.hash(
      identityHashCode(route),
      identityHashCode(_progress),
      _rerouting,
      _started,
      _dotOnRoute,
      context.isDarkMode,
      _dest,
    );
    // The line starts at the dot, so it is rebuilt when the dot moves too
    // (half a metre is enough to look attached, without rebuilding every
    // frame).
    final last = _polyDot;
    final dotMoved =
        last == null ||
        Geolocator.distanceBetween(
              last.latitude,
              last.longitude,
              dot.latitude,
              dot.longitude,
            ) >
            0.5;
    if (key != _polyKey || dotMoved) {
      _polyKey = key;
      _polyDot = dot;
      _polyCache = _buildPolylines(route, dot);
    }
    return _polyCache;
  }

  Set<Polyline> _buildPolylines(RouteInfo route, LatLng dot) {
    final pts = route.points;
    if (pts.isEmpty) return const <Polyline>{};

    final dark = context.isDarkMode;
    // While a new route loads, the old one turns grey.
    final lineColor = _rerouting
        ? const Color(0xFF9AA0A6)
        : dark
        ? const Color(0xFF3DD68C)
        : const Color(0xFF22A06B);
    const casingColor = Color(0xFF0F5C3A);

    // Like Google Maps, the line starts at the blue dot: only what is still
    // ahead of where the dot is drawn, measured from the drawn dot itself
    // (not the route's first point or the last fix), so the two never come
    // apart.
    final snap = pts.length < 2
        ? null
        : computeProgress(
            route,
            dot,
            hintSegment: _progress?.snap.segmentIndex,
          ).snap;
    final anchor = snap?.point ?? pts.first;
    final segmentIndex = snap?.segmentIndex ?? 0;

    final out = <Polyline>{};

    final startGap = Geolocator.distanceBetween(
      dot.latitude,
      dot.longitude,
      anchor.latitude,
      anchor.longitude,
    );
    // Off the route: a dashed line back to it. On it: the solid line runs
    // from the dot itself.
    if (startGap > 2 && !_dotOnRoute) {
      out.add(_dashedPolyline('routeStartGap', [dot, anchor], lineColor));
    }

    final solidPoints = <LatLng>[if (_dotOnRoute && startGap > 0.3) dot, anchor];
    for (var i = segmentIndex + 1; i < pts.length; i++) {
      solidPoints.add(pts[i]);
    }

    if (solidPoints.isNotEmpty) {
      final end = solidPoints.last;
      final endGap = Geolocator.distanceBetween(
        end.latitude,
        end.longitude,
        _dest.latitude,
        _dest.longitude,
      );

      if (endGap <= 2) {
        solidPoints[solidPoints.length - 1] = _dest;
      } else {
        out.add(_dashedPolyline('routeEndGap', [end, _dest], lineColor));
      }
    }

    if (solidPoints.length >= 2) {
      out.add(
        Polyline(
          polylineId: const PolylineId('routeCasing'),
          points: solidPoints,
          width: 12,
          color: casingColor,
          jointType: JointType.round,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          zIndex: 1,
        ),
      );
      out.add(
        Polyline(
          polylineId: const PolylineId('route'),
          points: solidPoints,
          width: 8,
          color: lineColor,
          jointType: JointType.round,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          zIndex: 2,
        ),
      );
    }

    return out;
  }

  Polyline _dashedPolyline(String id, List<LatLng> points, Color color) {
    return Polyline(
      polylineId: PolylineId(id),
      points: points,
      width: 4,
      color: color.withValues(alpha: 0.8),
      patterns: [PatternItem.dash(12), PatternItem.gap(8)],
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
    );
  }

  Widget _buildMapView(RouteInfo? route) {
    final progress = _progress;
    final space = widget.space;
    final mq = MediaQuery.of(context);
    final navigating = _started && !_arrived && route != null;

    // Banner: the next maneuver and, when there is one, the one after it.
    Widget? banner;
    if (navigating && progress != null) {
      final next = _nextStepIndex(route, progress);
      final nextStep = next >= 0 ? route.steps[next] : null;
      final then = next >= 0 && next + 1 < route.steps.length
          ? route.steps[next + 1]
          : null;
      banner = _InstructionBanner(
        icon: nextStep == null ? Icons.straight : maneuverIcon(nextStep.type),
        distanceText: formatDistance(progress.toNextMeters),
        instruction: nextStep?.instruction ?? 'Continue to your destination',
        thenIcon: then == null ? null : maneuverIcon(then.type),
        thenText: then?.instruction,
        rerouting: _rerouting,
        offRouteMeters: progress.offRouteMeters,
      );
    }

    final remaining = route == null || progress == null
        ? 0.0
        : _remainingSeconds(route, progress);
    final eta = TimeOfDay.fromDateTime(
      DateTime.now().add(Duration(seconds: remaining.round())),
    );
    final etaText = MaterialLocalizations.of(context).formatTimeOfDay(eta);
    final trip = _tripMeters;
    final fraction = trip == null || trip <= 0 || progress == null
        ? 0.0
        : (1 - progress.remainingMeters / trip).clamp(0.0, 1.0);

    final Widget bottom;
    if (_arrived) {
      bottom = _ArrivedCard(
        placeName: space.name,
        onStartVisit: _startVisit,
        onNotNow: () => context.pop(),
      );
    } else if (!_started && route != null && progress != null) {
      bottom = _PreviewCard(
        space: space,
        photo: _placePhoto(56),
        mode: _mode,
        routesByMode: _routesByMode,
        loading: _rerouting,
        onMode: _switchMode,
        onStart: _startDirections,
        onSteps: () => _showSteps(route),
        onOpenExternal: _openInGoogleMaps,
      );
    } else if (route != null && progress != null) {
      bottom = _ProgressCard(
        placeName: space.name,
        photo: _placePhoto(48),
        remainingTime: formatDuration(remaining),
        remainingDistance: formatDistance(_remainingMeters(progress)),
        arrivalTime: etaText,
        fraction: fraction,
        onSteps: () => _showSteps(route),
        onEnd: () => context.pop(),
      );
    } else {
      bottom = const SizedBox.shrink();
    }

    final startDot = _dotInitialized
        ? _animatedDot
        : (_displayGps ?? LatLng(space.lat, space.lng));

    // Keeps the Google logo and fitted routes clear of the cards. The camera
    // target sits in the middle of what is left, which is where the overlay
    // puck is drawn.
    final mapTop = mq.padding.top + (navigating ? 150 : 70);
    final mapBottom = navigating ? 190.0 : 280.0;

    return Stack(
      children: [
        // Any finger on the map stops following at once (Google Maps' "free
        // mode"). google_maps_flutter's camera callbacks cannot tell a
        // gesture from our own camera moves, and while following we move
        // the camera many times a second, so gestures were missed and the
        // puck stayed in the middle while the map showed somewhere else.
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _stopFollowing(),
          child: ListenableBuilder(
            listenable: _mapTick,
            builder: (context, _) {
              final dot = _dotInitialized
                  ? _animatedDot
                  : (_displayGps ?? LatLng(space.lat, space.lng));
              final coneIcon = _coneIcon;
              final showCone = _headingKnown && !_arrived && coneIcon != null;
              return GoogleMap(
            initialCameraPosition: CameraPosition(target: startDot, zoom: 17),
            style: context.isDarkMode ? _darkMapStyle : null,
            padding: EdgeInsets.only(top: mapTop, bottom: mapBottom),
            polylines: route == null || _arrived
                ? const <Polyline>{}
                : _cachedPolylines(route, dot),
            circles: {
              // Google Maps' light blue circle: how far off the location may
              // be. Hidden while the dot rides the route line with a good fix.
              if (_dotInitialized && !_arrived && _showAccuracyCircle)
                Circle(
                  circleId: const CircleId('accuracy'),
                  center: dot,
                  radius: math.min(_routeDot!.drawnAccuracy, 150),
                  fillColor: const Color(0x261A73E8),
                  strokeColor: const Color(0x4D1A73E8),
                  strokeWidth: 1,
                ),
            },
            polygons: {
              if (space.boundary.length >= 3)
                Polygon(
                  polygonId: const PolygonId('destination'),
                  points: space.boundary,
                  strokeWidth: 2,
                  strokeColor: AppColors.primaryGreen,
                  fillColor: AppColors.mintGreen.withValues(alpha: 0.25),
                ),
            },
            markers: {
              if (_userDotIcon != null &&
                  !_puckShown &&
                  (_dotInitialized || _displayGps != null))
                Marker(
                  markerId: const MarkerId('userDot'),
                  position: dot,
                  icon: showCone ? coneIcon : _userDotIcon!,
                  anchor: const Offset(0.5, 0.5),
                  // Flat: lies on the map, so the cone turns with the map.
                  flat: showCone,
                  rotation: showCone ? _dotHeading : 0,
                  draggable: false,
                  infoWindow: InfoWindow.noText,
                  zIndexInt: 3,
                ),
              Marker(
                markerId: const MarkerId('destination'),
                position: _dest,
                infoWindow: InfoWindow(
                  title: space.name,
                  snippet: space.address,
                ),
                draggable: _destinationNeedsReview && !_arrived,
                onDragEnd: (point) {
                  _onDestinationDragEnd(point);
                },
              ),
            },
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            onMapCreated: (c) {
              _map = c;
              if (!_started) unawaited(_fitRoute());
            },
            onCameraMove: _checkPuckMatchesCamera,
            onCameraMoveStarted: () {
              // A finger gesture (not our own animation) stops auto-follow.
              final ours = DateTime.now().difference(_lastOwnCameraMove) <
                  const Duration(milliseconds: 600);
              if (!ours && _following) {
                setState(() => _following = false);
              }
            },
              );
            },
          ),
        ),

        // The puck while following: fixed where the camera target is drawn,
        // turned by the heading relative to the map's own rotation.
        Positioned.fill(
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: _dotTick,
              builder: (context, _) {
                if (!_puckShown) return const SizedBox.shrink();
                return LayoutBuilder(
                  builder: (context, box) {
                    const half = UserPuck.size / 2;
                    final centerY =
                        mapTop + (box.maxHeight - mapTop - mapBottom) / 2;
                    return Stack(
                      children: [
                        Positioned(
                          left: box.maxWidth / 2 - half,
                          top: centerY - half,
                          child: UserPuck(
                            rotationDeg: _dotHeading - _cameraBearing,
                            halfDeg: _headingKnown ? _coneHalf : null,
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),

        // Debug builds only: what the GPS and the dot logic see, for tuning
        // on a real walk. Updated with every fix.
        if (kDebugMode && _routeDot != null)
          Positioned(
            left: 8,
            bottom: mapBottom + 8,
            child: IgnorePointer(
              child: _GpsDebugReadout(
                dot: _routeDot!,
                still: _stillness.stillAt(DateTime.now()),
                accelRms: _stillness.rms,
              ),
            ),
          ),

        // Top: back button (preview) or the turn banner, then the
        // "drag the pin to the entrance" bar when the entrance is unsure.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (banner != null)
                    banner
                  else
                    _RoundButton(
                      icon: Icons.arrow_back,
                      tooltip: 'Back',
                      onPressed: () => context.pop(),
                    ),
                  if (_destinationNeedsReview && !_arrived) ...[
                    const SizedBox(height: 10),
                    _DestinationReviewBar(onConfirm: _confirmDestination),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Bottom: recenter button above the card.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (navigating && !_following)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _RoundButton(
                        icon: Icons.my_location,
                        tooltip: 'Recenter',
                        accent: true,
                        onPressed: () {
                          setState(() => _following = true);
                          _followCamera(_currentDotPoint());
                        },
                      ),
                    ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0, 0.15),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(
                        _arrived
                            ? 'arrived'
                            : _started
                            ? 'progress'
                            : 'preview',
                      ),
                      child: bottom,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The place photo, or a green leaf tile when there is none.
  Widget _placePhoto(double size) {
    final url = widget.space.photoUrl?.trim();
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.25),
        gradient: const LinearGradient(
          colors: [Color(0xFF9FD3B4), Color(0xFF2E7D4F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(Icons.eco_outlined, color: Colors.white, size: size * 0.45),
    );
    if (url == null || url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.25),
      child: CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}

/// A calm dark map for dark mode (roads, parks and water still readable).
const _darkMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#1d2c25"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#9fb8aa"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#16221c"}]},
  {"featureType": "poi", "elementType": "geometry", "stylers": [{"color": "#22362c"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#1f4a33"}]},
  {"featureType": "poi.park", "elementType": "labels.text.fill", "stylers": [{"color": "#7fc4a0"}]},
  {"featureType": "road", "elementType": "geometry", "stylers": [{"color": "#33463c"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#1a2620"}]},
  {"featureType": "road.highway", "elementType": "geometry", "stylers": [{"color": "#4a5f53"}]},
  {"featureType": "transit", "elementType": "geometry", "stylers": [{"color": "#2a3a32"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#0f2a33"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#5d8a99"}]}
]
''';
