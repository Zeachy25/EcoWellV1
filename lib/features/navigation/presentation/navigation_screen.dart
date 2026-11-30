import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../geofence/data/geofence_service.dart';
import '../../map/domain/geo_utils.dart';
import '../../map/domain/green_space.dart';
import '../data/destination_geocoder.dart';
import '../data/directions_service.dart';
import '../data/ors_routing_service.dart' show RoutingException, TravelMode;
import '../domain/route_models.dart';
import '../domain/route_progress.dart';

part 'navigation_panels.dart';

/// In-app directions (Google routes, openrouteservice as backup):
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
    with SingleTickerProviderStateMixin {
  final _service = DirectionsService();
  final _geocoder = DestinationGeocoder();

  static const _maxAccuracyMeters = 30.0;
  static const _snapMeters = 30.0;
  static const _offRouteMeters = 40.0;
  static const _destinationReviewGapMeters = 50.0;
  static const _arrivalRadiusMeters = 20.0;
  static const _rerouteCooldown = Duration(seconds: 10);
  static const _smoothingFactor = 0.35;
  static const _dotAnimationDuration = Duration(milliseconds: 800);
  static const _userDotLogicalSize = 20.0;
  static const _userDotBorderWidth = 2.0;

  GoogleMapController? _map;
  BitmapDescriptor? _userDotIcon;
  Future<void>? _userDotIconFuture;
  StreamSubscription<Position>? _sub;
  late final GeofenceService _geofence;

  late final AnimationController _dotController;
  late Animation<LatLng> _dotAnimation;
  LatLng? _lastDrawnDot;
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
  LatLng? _destination;
  String? _destinationLabel;

  bool _destinationConfirmed = false;
  bool _destinationNeedsReview = false;
  int _offRouteFixes = 0;

  String? _error;
  bool _loading = true;
  bool _rerouting = false;
  bool _arrived = false;

  /// The camera follows the dot only after "Start directions".
  bool _following = false;
  bool _animating = false;
  double _bearing = 0;
  DateTime? _lastReroute;
  bool _visitStartedFromArrival = false;

  LatLng get _dest =>
      _destination ?? LatLng(widget.space.lat, widget.space.lng);

  LatLng get _animatedDot => _dotAnimation.value;

  @override
  void initState() {
    super.initState();

    _dotController = AnimationController(
      vsync: this,
      duration: _dotAnimationDuration,
    );
    _dotAnimation = AlwaysStoppedAnimation<LatLng>(
      LatLng(widget.space.lat, widget.space.lng),
    );
    _dotController.addListener(_onDotAnimationTick);

    // Directions need exact positions; the geofence shares the GPS stream.
    _geofence = ref.read(geofenceServiceProvider)..holdPrecise();
    if (widget.manualCheckIn) {
      _geofence.setManualNavigationTarget(widget.space.id);
    }
    _begin();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_userDotIconFuture != null) return;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    _userDotIconFuture = _createUserDotIcon(dpr).then((icon) {
      if (!mounted) return;
      setState(() => _userDotIcon = icon);
    });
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

  @override
  void dispose() {
    if (widget.manualCheckIn) {
      _geofence.clearManualNavigationTarget(
        widget.space.id,
        visitStarted: _visitStartedFromArrival,
      );
    }
    _geofence.releasePrecise();
    _dotController.removeListener(_onDotAnimationTick);
    _dotController.dispose();
    _sub?.cancel();
    _map?.dispose();
    super.dispose();
  }

  void _startVisit() {
    _visitStartedFromArrival = true;
    context.push<void>('/visit', extra: widget.space);
  }

  bool _isUsablePosition(Position p) {
    return p.latitude.isFinite &&
        p.longitude.isFinite &&
        p.accuracy.isFinite &&
        p.accuracy <= _maxAccuracyMeters;
  }

  LatLng _rawLatLng(Position p) => LatLng(p.latitude, p.longitude);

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

  LatLng _smoothPosition(LatLng? previous, LatLng next) {
    final last = previous;
    if (last == null) return next;

    final jump = Geolocator.distanceBetween(
      last.latitude,
      last.longitude,
      next.latitude,
      next.longitude,
    );
    if (jump > 100) return next;

    return LatLng(
      last.latitude + (next.latitude - last.latitude) * _smoothingFactor,
      last.longitude + (next.longitude - last.longitude) * _smoothingFactor,
    );
  }

  Future<GeocodedDestination?> _resolveDestination() async {
    try {
      return await _geocoder.resolve(
        name: widget.space.name,
        address: widget.space.address,
        near: LatLng(widget.space.lat, widget.space.lng),
      );
    } catch (e) {
      logDebug('Destination lookup failed: $e');
      return null;
    }
  }

  bool _nearDestination(Position p, LatLng dest) {
    return Geolocator.distanceBetween(
          p.latitude,
          p.longitude,
          dest.latitude,
          dest.longitude,
        ) <=
        _arrivalRadiusMeters;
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
    _dotController.stop();
    _dotInitialized = true;
    _lastDrawnDot = point;
    _dotAnimation = AlwaysStoppedAnimation<LatLng>(point);
  }

  void _animateDotTo(LatLng target) {
    if (!mounted) return;

    final start = _lastDrawnDot;
    if (!_dotInitialized || start == null) {
      _setDotInitial(target);
      return;
    }

    final gap = Geolocator.distanceBetween(
      start.latitude,
      start.longitude,
      target.latitude,
      target.longitude,
    );
    if (gap < 0.5) {
      _dotController.stop();
      _dotAnimation = AlwaysStoppedAnimation<LatLng>(target);
      _lastDrawnDot = target;
      return;
    }

    _dotController.stop();
    _dotController.reset();
    _dotAnimation = LatLngTween(
      begin: start,
      end: target,
    ).chain(CurveTween(curve: Curves.easeOut)).animate(_dotController);
    _dotController.forward();
  }

  void _onDotAnimationTick() {
    if (!mounted) return;

    final value = _dotAnimation.value;
    _lastDrawnDot = value;

    if (_following) _followAnimatedDot(value);
    setState(() {});
  }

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

    if (isInsideGeofence(pos, widget.space)) {
      setState(() {
        _loading = false;
        _arrived = true;
      });
      return;
    }

    final resolved = await _resolveDestination();
    if (!mounted) return;

    final dest = resolved?.point ?? LatLng(widget.space.lat, widget.space.lng);
    setState(() {
      _destination = dest;
      _destinationLabel = resolved?.label;
    });

    if (_nearDestination(pos, dest)) {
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
        final display = _displayGps ?? origin;
        final initialProgress = _progress;
        if (initialProgress != null) {
          _setDotInitial(_dotPoint(initialProgress, display));
        }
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

    setState(() {
      _route = route;
      _progress = computeProgress(route, display);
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

  void _listen() {
    _sub?.cancel();

    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
        intervalDuration: const Duration(seconds: 1),
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
      );
    }

    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (Object e) {
        logDebug('Position stream error: $e');
      },
    );
  }

  void _onPosition(Position p) {
    final route = _route;
    if (route == null || _arrived || !_isUsablePosition(p)) return;

    final raw = _rawLatLng(p);
    final display = _smoothPosition(_displayGps, raw);

    final progress = computeProgress(route, display);
    final rawSnap = snapToRoute(raw, route.points);
    final arrived =
        isInsideGeofence(p, widget.space) || _nearDestination(p, _dest);

    setState(() {
      _pos = p;
      _displayGps = display;
      _progress = progress;
      _arrived = arrived;
    });

    if (arrived) {
      _sub?.cancel();
      return;
    }

    if (p.speed > 1 && p.heading >= 0) _bearing = p.heading;

    final targetDot = _dotPoint(progress, raw);
    _animateDotTo(targetDot);
    if (_following) _followCamera(_animatedDot);

    if (rawSnap.distanceMeters > _offRouteMeters) {
      _offRouteFixes++;
      if (_offRouteFixes >= 3) _maybeReroute(p);
    } else {
      _offRouteFixes = 0;
    }
  }

  LatLng _dotPoint(RouteProgress progress, LatLng raw) {
    if (progress.snap.distanceMeters <= _snapMeters) {
      return progress.snap.point;
    }
    return _displayGps ?? raw;
  }

  LatLng _currentDotPoint() => _animatedDot;

  Future<void> _runCameraUpdate(
    Future<void> Function(GoogleMapController controller) update,
  ) async {
    final c = _map;
    if (c == null) return;

    _cameraUpdates++;
    _animating = true;
    try {
      await update(c);
    } catch (_) {
      // The map may be closing; ignore.
    } finally {
      _cameraUpdates--;
      if (_cameraUpdates == 0 && mounted) {
        _animating = false;
      }
    }
  }

  Future<void> _followCamera(LatLng target) {
    return _runCameraUpdate((c) {
      return c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 18, bearing: _bearing, tilt: 40),
        ),
      );
    });
  }

  void _followAnimatedDot(LatLng target) {
    _runCameraUpdate((c) => c.moveCamera(CameraUpdate.newLatLng(target)));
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
    setState(() {
      _started = true;
      _following = true;
      _tripMeters = progress?.remainingMeters ?? _route?.polylineLength;
    });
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _StepsSheet(
        steps: route.steps,
        activeIndex: _started ? _nextStepIndex(route, progress) : 0,
        remainingTime: formatDuration(_remainingSeconds(route, progress)),
        remainingDistance: formatDistance(progress.remainingMeters),
      ),
    );
  }

  double _remainingSeconds(RouteInfo route, RouteProgress progress) =>
      route.distanceMeters <= 0
      ? 0.0
      : route.durationSeconds *
            (progress.remainingMeters / route.distanceMeters);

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

    final progress = _progress;
    // In the preview the whole route shows; once started, only what is
    // still ahead of the dot.
    final anchor = _started ? (progress?.snap.point ?? pts.first) : pts.first;
    final segmentIndex = _started ? (progress?.snap.segmentIndex ?? 0) : 0;

    final out = <Polyline>{};

    final startGap = Geolocator.distanceBetween(
      dot.latitude,
      dot.longitude,
      anchor.latitude,
      anchor.longitude,
    );
    if (startGap > 2) {
      out.add(_dashedPolyline('routeStartGap', [dot, anchor], lineColor));
    }

    final solidPoints = <LatLng>[anchor];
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
    final dot = _dotInitialized
        ? _animatedDot
        : (_displayGps ?? LatLng(space.lat, space.lng));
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
        attribution: route.provider == RouteProvider.openrouteservice,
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
        remainingDistance: formatDistance(progress.remainingMeters),
        arrivalTime: etaText,
        fraction: fraction,
        attribution: route.provider == RouteProvider.openrouteservice,
        onSteps: () => _showSteps(route),
        onEnd: () => context.pop(),
      );
    } else {
      bottom = const SizedBox.shrink();
    }

    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(target: dot, zoom: 17),
          style: context.isDarkMode ? _darkMapStyle : null,
          // Keeps the Google logo and fitted routes clear of the cards.
          padding: EdgeInsets.only(
            top: mq.padding.top + (navigating ? 150 : 70),
            bottom: navigating ? 190 : 280,
          ),
          polylines: route == null || _arrived
              ? const <Polyline>{}
              : _buildPolylines(route, dot),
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
            if (_userDotIcon != null && (_dotInitialized || _displayGps != null))
              Marker(
                markerId: const MarkerId('userDot'),
                position: dot,
                icon: _userDotIcon!,
                anchor: const Offset(0.5, 0.5),
                flat: false,
                draggable: false,
                infoWindow: InfoWindow.noText,
                zIndexInt: 3,
              ),
            Marker(
              markerId: const MarkerId('destination'),
              position: _dest,
              infoWindow: InfoWindow(
                title: space.name,
                snippet: _destinationLabel,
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
          onCameraMoveStarted: () {
            // A finger gesture (not our own animation) stops auto-follow.
            if (!_animating && _following) {
              setState(() => _following = false);
            }
          },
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
