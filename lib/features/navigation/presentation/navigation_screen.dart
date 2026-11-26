import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/location_service.dart';
import '../../../core/utils/format.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../map/domain/geo_utils.dart';
import '../../map/domain/green_space.dart';
import '../data/destination_geocoder.dart';
import '../data/ors_routing_service.dart';
import '../domain/route_models.dart';
import '../domain/route_progress.dart';

/// In-app walking directions: route line, live position, next instruction,
/// automatic re-routing, and an arrival prompt that offers "Start visit".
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
  final _service = OrsRoutingService();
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

  late final AnimationController _dotController;
  late Animation<LatLng> _dotAnimation;
  LatLng? _lastDrawnDot;
  bool _dotInitialized = false;
  int _cameraUpdates = 0;

  RouteInfo? _route;
  RouteProgress? _progress;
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
  bool _following = true;
  bool _animating = false;
  double _bearing = 0;
  DateTime? _lastReroute;
  bool _visitStartedFromArrival = false;

  LatLng get _dest => _destination ?? LatLng(widget.space.lat, widget.space.lng);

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

    if (widget.manualCheckIn) {
      ref
          .read(geofenceServiceProvider)
          .setManualNavigationTarget(widget.space.id);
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
    final radius =
        (_userDotLogicalSize / 2 - _userDotBorderWidth / 2) * dpr;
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
      ref
          .read(geofenceServiceProvider)
          .clearManualNavigationTarget(
            widget.space.id,
            visitStarted: _visitStartedFromArrival,
          );
    }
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
      debugPrint('Destination lookup failed: $e');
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
    _dotAnimation = LatLngTween(begin: start, end: target)
        .chain(CurveTween(curve: Curves.easeOut))
        .animate(_dotController);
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
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _rerouting = true);
    }

    try {
      final route = await _service.bestWalkingRoute(from: origin, to: _dest);
      if (!mounted) return;

      _applyRoute(route, origin);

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
      debugPrint('Navigation route error: $e');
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
      debugPrint('Open in Google Maps failed: $e');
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

    _sub = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen(_onPosition, onError: (Object e) {
      debugPrint('Position stream error: $e');
    });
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
      return c.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target: target,
        zoom: 18,
        bearing: _bearing,
        tilt: 40,
      )));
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
    if (last != null &&
        DateTime.now().difference(last) < _rerouteCooldown) {
      return;
    }

    _lastReroute = DateTime.now();
    setState(() => _rerouting = true);

    try {
      final route = await _service.bestWalkingRoute(
        from: _rawLatLng(p),
        to: _dest,
      );
      if (!mounted) return;
      _applyRoute(route, _rawLatLng(p));
    } catch (e) {
      debugPrint('Reroute failed: $e');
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
    await _loadRoute(origin: origin, initial: false);
  }

  // ---- UI ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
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
    if (route == null) return _buildAlreadyThere();
    return _buildNavigation(route);
  }

  Widget _buildAlreadyThere() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.flag, size: 72, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              'You are already at ${widget.space.name}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'You are inside the location. Start your check-in when you are ready.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _startVisit,
              child: const Text('Start check-in'),
            ),
            TextButton(
              onPressed: () => context.pop(),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }

  Set<Polyline> _buildPolylines(RouteInfo route, LatLng dot) {
    final pts = route.points;
    if (pts.isEmpty) return const <Polyline>{};

    final progress = _progress;
    final anchor = progress?.snap.point ?? pts.first;
    final segmentIndex = progress?.snap.segmentIndex ?? 0;

    final out = <Polyline>{};

    final startGap = Geolocator.distanceBetween(
      dot.latitude,
      dot.longitude,
      anchor.latitude,
      anchor.longitude,
    );
    if (startGap > 2) {
      out.add(_dashedPolyline('routeStartGap', [dot, anchor]));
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
        out.add(_dashedPolyline('routeEndGap', [end, _dest]));
      }
    }

    if (solidPoints.length >= 2) {
      out.add(Polyline(
        polylineId: const PolylineId('routeCasing'),
        points: solidPoints,
        width: 12,
        color: Colors.white,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: 1,
      ));
      out.add(Polyline(
        polylineId: const PolylineId('route'),
        points: solidPoints,
        width: 8,
        color: Colors.blue.shade700,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: 2,
      ));
    }

    return out;
  }

  Polyline _dashedPolyline(String id, List<LatLng> points) {
    return Polyline(
      polylineId: PolylineId(id),
      points: points,
      width: 4,
      color: Colors.blue.shade300.withValues(alpha: 0.9),
      patterns: [PatternItem.dash(12), PatternItem.gap(8)],
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
    );
  }

  Widget _buildNavigation(RouteInfo route) {
    final progress = _progress!;
    final space = widget.space;

    final dot = _animatedDot;

    final steps = route.steps;
    final rawStepIndex = progress.stepIndex;
    final currentStepIndex = steps.isEmpty
        ? -1
        : rawStepIndex < 0
            ? 0
            : rawStepIndex >= steps.length
                ? steps.length - 1
                : rawStepIndex;
    final nextStepIndex = currentStepIndex + 1;
    final nextStep = nextStepIndex < steps.length ? steps[nextStepIndex] : null;

    String instruction;
    IconData icon;
    if (_arrived) {
      instruction = 'You have arrived';
      icon = Icons.flag;
    } else if (nextStep != null) {
      instruction = nextStep.instruction;
      icon = _iconForType(nextStep.type);
    } else {
      instruction = 'Continue to your destination';
      icon = Icons.straight;
    }

    final remainingTime = route.distanceMeters <= 0
        ? 0.0
        : route.durationSeconds *
            (progress.remainingMeters / route.distanceMeters);

    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: dot,
            zoom: 17,
          ),
          polylines: _buildPolylines(route, dot),
          polygons: {
            if (space.boundary.length >= 3)
              Polygon(
                polygonId: const PolygonId('destination'),
                points: space.boundary,
                strokeWidth: 2,
                strokeColor: Colors.green.shade800,
                fillColor: Colors.green.withValues(alpha: 0.25),
              ),
          },
          markers: {
            if (_userDotIcon != null)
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
              draggable: _destinationNeedsReview,
              onDragEnd: (point) {
                _onDestinationDragEnd(point);
              },
            ),
          },
          myLocationEnabled: false,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          onMapCreated: (c) => _map = c,
          onCameraMoveStarted: () {
            // A finger gesture (not our own animation) stops auto-follow.
            if (!_animating && _following) {
              setState(() => _following = false);
            }
          },
        ),

        // Next instruction
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _InstructionBanner(
            icon: icon,
            distanceText:
                _arrived ? '' : formatDistance(progress.toNextMeters),
            instruction: instruction,
            rerouting: _rerouting,
          ),
        ),

        if (_destinationNeedsReview && !_arrived)
          Positioned(
            top: 100,
            left: 16,
            right: 16,
            child: _DestinationReviewBar(
              onConfirm: _confirmDestination,
            ),
          ),

        // Bottom panel
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!_following && !_arrived)
                Padding(
                  padding: const EdgeInsets.only(right: 16, bottom: 8),
                  child: FloatingActionButton.small(
                    heroTag: 'recenter',
                    tooltip: 'Recenter',
                    onPressed: () {
                      setState(() => _following = true);
                      _followCamera(_currentDotPoint());
                    },
                    child: const Icon(Icons.my_location),
                  ),
                ),
              _BottomPanel(
                arrived: _arrived,
                placeName: space.name,
                remainingDistance: formatDistance(progress.remainingMeters),
                remainingTime: formatDuration(remainingTime),
                onEnd: () => context.pop(),
                onStartVisit: _startVisit,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// openrouteservice maneuver codes -> icons.
  IconData _iconForType(int type) {
    switch (type) {
      case 0:
        return Icons.turn_left;
      case 1:
        return Icons.turn_right;
      case 2:
        return Icons.turn_sharp_left;
      case 3:
        return Icons.turn_sharp_right;
      case 4:
        return Icons.turn_slight_left;
      case 5:
        return Icons.turn_slight_right;
      case 6:
        return Icons.straight;
      case 7:
      case 8:
        return Icons.roundabout_left;
      case 9:
        return Icons.u_turn_left;
      case 10:
        return Icons.flag;
      case 11:
        return Icons.navigation;
      case 12:
        return Icons.fork_left;
      case 13:
        return Icons.fork_right;
      default:
        return Icons.straight;
    }
  }
}

class LatLngTween extends Tween<LatLng> {
  LatLngTween({
    required LatLng begin,
    required LatLng end,
  }) : super(begin: begin, end: end);

  @override
  LatLng lerp(double t) => LatLng(
        begin!.latitude + (end!.latitude - begin!.latitude) * t,
        begin!.longitude + (end!.longitude - begin!.longitude) * t,
      );
}

class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({
    required this.icon,
    required this.distanceText,
    required this.instruction,
    required this.rerouting,
  });

  final IconData icon;
  final String distanceText;
  final String instruction;
  final bool rerouting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: scheme.primaryContainer,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 40, color: scheme.onPrimaryContainer),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (distanceText.isNotEmpty)
                    Text(
                      distanceText,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  Text(
                    rerouting ? 'Rerouting...' : instruction,
                    style: textTheme.bodyLarge
                        ?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationReviewBar extends StatelessWidget {
  const _DestinationReviewBar({
    required this.onConfirm,
  });

  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.edit_location, color: scheme.primary),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Drag the pin to the entrance, then confirm.'),
            ),
            TextButton(
              onPressed: onConfirm,
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.arrived,
    required this.placeName,
    required this.remainingDistance,
    required this.remainingTime,
    required this.onEnd,
    required this.onStartVisit,
  });

  final bool arrived;
  final String placeName;
  final String remainingDistance;
  final String remainingTime;
  final VoidCallback onEnd;
  final VoidCallback onStartVisit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (arrived) ...[
                Row(
                  children: [
                    Icon(Icons.flag, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'You have arrived at $placeName',
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text('Start your check-in when you are ready.'),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: onStartVisit,
                  child: const Text('Start check-in'),
                ),
                TextButton(onPressed: onEnd, child: const Text('Not now')),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            remainingTime,
                            style: textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text('$remainingDistance remaining'),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: onEnd,
                      child: const Text('End'),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Text(
                'Routes \u00a9 openrouteservice.org | '
                'Map data \u00a9 OpenStreetMap contributors',
                style: textTheme.bodySmall?.copyWith(fontSize: 10),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onClose,
    this.onOpenExternal,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onClose;
  final VoidCallback? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.alt_route,
                size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
            if (onOpenExternal != null)
              TextButton(
                onPressed: onOpenExternal,
                child: const Text('Open in Google Maps'),
              ),
            TextButton(onPressed: onClose, child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}
