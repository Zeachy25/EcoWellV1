import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../../shared/widgets/user_puck.dart';
import '../../community/domain/post_attachment.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../data/run_recorder.dart';
import '../data/run_repository.dart';
import '../data/run_sync_service.dart';
import '../domain/run_models.dart';
import 'run_celebration_view.dart';
import 'run_save_view.dart';

part 'record_run_panels.dart';

/// Quick Run, laid out like Strava's record screen:
///
/// * full-screen map with the route drawn as you move, map style / 3D /
///   recenter buttons and an optional green-space overlay;
/// * a floating stats card (time, live pace, distance) that can expand to
///   a full-screen stats view;
/// * a bottom sheet with the activity type, a big round Start, then Pause,
///   then Resume / Finish;
/// * Finish opens the Save Activity screen (title, description, how it
///   felt, private notes) while the recorder stays paused, so "Resume"
///   can still continue; Save shows a short "Well done" screen.
///
/// Works offline; finished runs sync when the network returns.
class RecordRunScreen extends ConsumerStatefulWidget {
  const RecordRunScreen({super.key});

  @override
  ConsumerState<RecordRunScreen> createState() => _RecordRunScreenState();
}

class _RecordRunScreenState extends ConsumerState<RecordRunScreen>
    with WidgetsBindingObserver {
  /// Manila, used only until the first GPS fix arrives.
  static const _fallbackTarget = LatLng(14.5995, 120.9842);

  GoogleMapController? _map;
  LatLng? _lastFollowed;
  bool _centeredOnce = false;

  /// The camera follows the runner until they drag or zoom the map, like
  /// Google Maps; the recenter button turns following back on.
  bool _following = true;
  Offset? _pointerDownAt;
  int _pointers = 0;

  /// The blue dot as a map marker (so it stays on its spot when the map is
  /// dragged), with and without the direction cone.
  BitmapDescriptor? _dotIcon;
  BitmapDescriptor? _coneIcon;
  StreamSubscription<CompassEvent>? _compassSub;
  double? _heading;
  DateTime? _headingAt;

  RunActivityType _type = RunActivityType.walk;

  /// The run waiting on the Save Activity screen. The recorder is paused
  /// (not finished) while this is set.
  RunRecord? _saveDraft;

  /// The saved run, shown on the "Well done" screen.
  RunRecord? _celebrating;

  bool _starting = false;
  bool _saving = false;

  // Map controls.
  MapType _mapType = MapType.normal;
  bool _tilt3d = false;
  bool _showGreenSpaces = false;
  bool _greenHintDismissed = false;
  bool _statsExpanded = false;

  // GPS status before the start (Strava's "Acquiring GPS" strip).
  Timer? _gpsTimer;
  bool _gpsBusy = false;
  _GpsStatus _gps = _GpsStatus.acquiring;
  double? _gpsAccuracy;

  bool _recoveryChecked = false;
  Completer<void>? _returnedFromSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _compassSub = FlutterCompass.events?.listen(_onCompass);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPuckIcons();
      _checkUnfinishedRun();
      _pollGps();
      _gpsTimer = Timer.periodic(const Duration(seconds: 4), (_) => _pollGps());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _compassSub?.cancel();
    _gpsTimer?.cancel();
    _map?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final completer = _returnedFromSettings;
    if (completer != null && !completer.isCompleted) {
      // Give the system a beat to settle the permission change.
      Timer(const Duration(seconds: 1), completer.complete);
    }
    // Location may have been switched on in the meantime.
    _pollGps();
  }

  // ---- GPS status (idle only) ------------------------------------------------

  /// Checks the GPS fix every few seconds before the start, so the card
  /// can say "Acquiring GPS" / "GPS ready" like Strava. One-shot requests
  /// only: the shared position stream is left to the geofence and the
  /// recorder.
  Future<void> _pollGps() async {
    if (_gpsBusy || !mounted) return;
    if (ref.read(runRecorderProvider).state.value.isTracking) return;
    _gpsBusy = true;
    try {
      final pos = await LocationService.freshPositionIfPermitted();
      if (!mounted) return;
      if (pos == null) {
        final access = await LocationService.accessStatus();
        if (!mounted) return;
        setState(() {
          _gpsAccuracy = null;
          _gps = access == LocationAccess.ready
              ? _GpsStatus.acquiring
              : _GpsStatus.unavailable;
        });
        return;
      }
      setState(() {
        _gpsAccuracy = pos.accuracy;
        _gps = pos.accuracy <= RunRecorder.maxAccuracy
            ? _GpsStatus.ready
            : _GpsStatus.weak;
      });
      if (!_centeredOnce) {
        _centeredOnce = true;
        _moveCamera(LatLng(pos.latitude, pos.longitude), zoom: 16.5);
      }
    } finally {
      _gpsBusy = false;
    }
  }

  Future<void> _enableLocation() async {
    await LocationService.requestOrOpenSettings();
    await _pollGps();
  }

  // ---- interrupted-run recovery ------------------------------------------

  Future<void> _checkUnfinishedRun() async {
    if (_recoveryChecked) return;
    _recoveryChecked = true;

    final recorder = ref.read(runRecorderProvider);
    if (recorder.state.value.isTracking) return;

    final repo = ref.read(runRepositoryProvider);
    final active = await repo.activeRun();
    if (active == null || !mounted) return;

    // A leftover blip is not a run worth recovering.
    if (active.durationSeconds < 10 && active.path.length < 2) {
      await repo.discardCheckpoint(active.id);
      return;
    }

    final resumeRun = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Unfinished Quick Run'),
        content: Text(
          'Your ${active.type.label.toLowerCase()} from '
          '${formatShortDate(active.startedAt)} at '
          '${formatTime(active.startedAt)} was interrupted. '
          'Continue it or throw it away?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (resumeRun == true) {
      await recorder.resume(active);
    } else {
      await repo.discardCheckpoint(active.id);
    }
  }

  // ---- start / pause / finish -------------------------------------------------

  // ---- The blue dot -------------------------------------------------------

  Future<void> _loadPuckIcons() async {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final icons = await Future.wait([_puckIcon(dpr, null), _puckIcon(dpr, 35)]);
    if (!mounted) return;
    setState(() {
      _dotIcon = icons[0];
      _coneIcon = icons[1];
    });
  }

  /// Same look as the dot on the other maps; the dot is in the middle of
  /// the image, so the marker's anchor (0.5, 0.5) puts it on the position.
  static Future<BitmapDescriptor> _puckIcon(double dpr, double? halfDeg) async {
    const r = puckConeRadius;
    final size = (r * 2 * dpr).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(dpr);
    paintUserPuck(canvas, const Offset(r, r), halfDeg: halfDeg);
    final image = await recorder.endRecording().toImage(size, size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      imagePixelRatio: dpr,
    );
  }

  /// Turns the cone with the phone; small wobbles (under 5°) are ignored so
  /// the map is not redrawn many times a second.
  void _onCompass(CompassEvent e) {
    final h = e.heading;
    if (h == null || !h.isFinite || !mounted) return;
    final now = DateTime.now();
    final old = _heading;
    _headingAt = now;
    if (old != null) {
      final diff = ((h - old + 540) % 360 - 180).abs();
      if (diff < 5) return;
    }
    setState(() => _heading = (h + 360) % 360);
  }

  /// A compass reading from the last few seconds (else no cone).
  bool get _headingFresh {
    final at = _headingAt;
    return _heading != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 3);
  }

  // ---- Following the runner -----------------------------------------------

  void _onPointerDown(PointerDownEvent e) {
    _pointers++;
    _pointerDownAt = e.position;
    if (_pointers > 1) _stopFollowing(); // pinch to zoom
  }

  void _onPointerMove(PointerMoveEvent e) {
    final down = _pointerDownAt;
    if (down != null && (e.position - down).distance > 10) _stopFollowing();
  }

  void _onPointerUp(PointerEvent e) {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers == 0) _pointerDownAt = null;
  }

  /// The user moved the map: it stays where they put it until recenter.
  void _stopFollowing() {
    if (_following) setState(() => _following = false);
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      if (!await LocationService.ensurePermission()) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location is needed to record your run. '
              'Turn it on in Settings and try again.',
            ),
          ),
        );
        return;
      }
      await _ensureBackgroundTracking();
      if (!mounted) return;
      final started = await ref.read(runRecorderProvider).start(_type);
      if (!mounted) return;
      if (started) {
        setState(() => _following = true);
        await HapticFeedback.mediumImpact();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not start recording. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// Best effort: ask for "allow all the time" so the run keeps going with
  /// the screen off. The recording starts either way - EcoWell's running
  /// notification keeps tracking while the app is minimized even without it.
  Future<void> _ensureBackgroundTracking() async {
    if (await LocationService.hasBackgroundPermission()) return;
    if (!mounted) return;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.lock_outline),
        title: const Text('Keep recording in your pocket?'),
        content: const Text(
          'Choose "Allow all the time" so Quick Run keeps tracking with '
          'your screen off. Recording still works with just '
          '"While using the app", just less reliably when closed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;

    // Android 10 answers with the system dialog; 11+ only accepts a trip
    // through the app settings screen.
    final permission = await Geolocator.requestPermission();
    if (!mounted || permission == LocationPermission.always) return;
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return;
    }

    final openSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('One more step'),
        content: const Text(
          'On the next screen, choose "Allow all the time" for EcoWell, '
          'then come back to start your run.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (openSettings != true || !mounted) return;

    final returned = _returnedFromSettings = Completer<void>();
    await Geolocator.openAppSettings();
    await returned.future.timeout(const Duration(minutes: 2), onTimeout: () {});
  }

  void _pause() {
    unawaited(HapticFeedback.lightImpact());
    ref.read(runRecorderProvider).pause();
  }

  void _resume() {
    unawaited(HapticFeedback.lightImpact());
    ref.read(runRecorderProvider).resumePaused();
  }

  /// Finish = open the Save Activity screen. Nothing is stopped yet.
  void _openSave() {
    final recorder = ref.read(runRecorderProvider);
    recorder.pause();
    setState(() {
      _statsExpanded = false;
      _saveDraft = recorder.snapshot();
    });
  }

  /// "Resume" on the Save Activity screen: back to the paused recorder.
  void _closeSave() => setState(() => _saveDraft = null);

  Future<void> _save(RunSaveDetails details) async {
    if (_saving || _saveDraft == null) return;
    final repo = ref.read(runRepositoryProvider);
    final recorder = ref.read(runRecorderProvider);
    final sync = ref.read(runSyncServiceProvider);
    // Kept for after the celebration, when this screen may already be gone.
    final container = ProviderScope.containerOf(context, listen: false);

    final uid = repo.currentUserId;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in again to save your run.')),
      );
      return;
    }

    setState(() => _saving = true);
    // Saved from a snapshot first and only then stopped, so a failed write
    // leaves the paused run intact and Save can simply be tapped again.
    final saved = recorder
        .snapshot()
        .copyWith(userId: uid, type: details.type)
        .withDetails(
          title: details.title,
          description: details.description,
          feeling: details.feeling,
          privateNotes: details.privateNotes,
        );
    try {
      await repo.save(saved);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the run. Please try again.'),
          ),
        );
      }
      return;
    }
    recorder
      ..finish()
      ..reset();
    container.invalidate(runHistoryProvider);
    if (!mounted) return;

    unawaited(HapticFeedback.heavyImpact());
    setState(() {
      _saving = false;
      _saveDraft = null;
      _celebrating = saved;
    });

    // Upload straight away when online; queued rows are retried by
    // MainShell whenever the network comes back. The "Well done" screen
    // stays until the user taps Done or Share this run.
    await sync
        .syncAll()
        .then((synced) {
          if (synced) container.invalidate(runHistoryProvider);
        })
        .catchError((Object _) {});
  }

  Future<void> _discard() async {
    final recorder = ref.read(runRecorderProvider);
    await recorder.discard();
    if (mounted) context.pop();
  }

  // ---- leaving -----------------------------------------------------------

  Future<void> _onBackBlocked() async {
    // Back on the save screen means "Resume", like Strava.
    if (_saveDraft != null) {
      _closeSave();
      return;
    }
    if (_statsExpanded) {
      setState(() => _statsExpanded = false);
      return;
    }

    final recorder = ref.read(runRecorderProvider);
    if (!recorder.state.value.isTracking) return;

    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quick Run is still recording'),
        content: const Text(
          'Keep it going and come back to this screen, or stop and '
          'throw the run away?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Stop & discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep recording'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) await _discard();
  }

  // ---- map ---------------------------------------------------------------------

  CameraPosition _cameraAt(LatLng target, {double? zoom}) => CameraPosition(
    target: target,
    zoom: zoom ?? (_tilt3d ? 17.5 : 17),
    tilt: _tilt3d ? 60 : 0,
  );

  void _moveCamera(LatLng target, {double? zoom}) {
    _lastFollowed = target;
    unawaited(
      _map?.animateCamera(
        CameraUpdate.newCameraPosition(_cameraAt(target, zoom: zoom)),
      ),
    );
  }

  Future<void> _recenter() async {
    setState(() => _following = true);
    final tracked = ref.read(runRecorderProvider).state.value.lastPosition;
    if (tracked != null) {
      _moveCamera(tracked);
      return;
    }
    final pos = await LocationService.positionIfPermitted();
    if (pos == null || !mounted) return;
    _moveCamera(LatLng(pos.latitude, pos.longitude));
  }

  void _toggle3d() {
    setState(() => _tilt3d = !_tilt3d);
    final target = _lastFollowed;
    if (target != null) _moveCamera(target);
  }

  /// Follows the smoothed position, which changes about once a second. Each
  /// move glides for a little less than that, so the camera moves steadily
  /// instead of jumping and stopping.
  void _followCamera(RunState state) {
    final target = state.lastPosition;
    if (target == null || _map == null || !state.isTracking) return;
    if (!_following) return; // the user moved the map
    if (target == _lastFollowed) return;
    _lastFollowed = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _map?.animateCamera(
        CameraUpdate.newCameraPosition(_cameraAt(target)),
        duration: const Duration(milliseconds: 900),
      );
    });
  }

  Future<void> _openLayers() async {
    final choice = await showEcoSheet<_LayerChoice>(
      context: context,
      showDragHandle: true,
      builder: (ctx) =>
          _LayersSheet(mapType: _mapType, showGreenSpaces: _showGreenSpaces),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _mapType = choice.mapType;
      _showGreenSpaces = choice.showGreenSpaces;
      _greenHintDismissed = true;
    });
  }

  Future<void> _pickType() async {
    final picked = await showEcoSheet<RunActivityType>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _TypeSheet(selected: _type),
    );
    if (picked != null && mounted) setState(() => _type = picked);
  }

  /// The recorded path, plus [tail] (the current smoothed position) so the
  /// line reaches the dot: points are only added once the user is past the
  /// GPS error from the last one.
  Set<Polyline> _routeLines(List<RunPoint> path, {LatLng? tail}) {
    final points = [
      for (final p in path) p.latLng,
      if (tail != null && path.isNotEmpty) tail,
    ];
    if (points.length < 2) return const {};
    return {
      // Dark casing under a bright line keeps the route readable on both
      // the street map and satellite imagery, like Strava's orange trace.
      Polyline(
        polylineId: const PolylineId('run-casing'),
        points: points,
        width: 11,
        color: AppColors.forestDeep,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: 1,
      ),
      Polyline(
        polylineId: const PolylineId('run'),
        points: points,
        width: 7,
        color: AppColors.mintGreen,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: 2,
      ),
    };
  }

  Set<Polygon> _greenSpacePolygons(List<GreenSpace> spaces) => {
    for (final s in spaces)
      if (s.boundary.length >= 3)
        Polygon(
          polygonId: PolygonId(s.id),
          points: s.boundary,
          strokeWidth: 2,
          strokeColor: AppColors.primaryGreen,
          fillColor: AppColors.jade.withValues(alpha: 0.22),
        ),
  };

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final recorder = ref.watch(runRecorderProvider);
    // Watched here, not inside the ListenableBuilder below, so Riverpod
    // keeps these subscriptions across rebuilds of this screen.
    final online = ref.watch(isOnlineProvider);
    final spaces = _showGreenSpaces
        ? ref.watch(greenSpacesProvider).value ?? const <GreenSpace>[]
        : const <GreenSpace>[];

    return ListenableBuilder(
      listenable: recorder.state,
      builder: (context, _) {
        final state = recorder.state.value;
        _followCamera(state);

        final canPop =
            !state.isTracking && _saveDraft == null && !_statsExpanded;

        final Widget body;
        if (_celebrating != null) {
          final saved = _celebrating!;
          body = RunCelebrationView(
            record: saved,
            onDone: () => context.pop(),
            // Replaces this screen, so Back from the post goes home.
            onShare: () =>
                context.pushReplacement('/post/new', extra: RunAttachment(saved)),
          );
        } else if (_saveDraft != null) {
          body = RunSaveView(
            draft: _saveDraft!,
            saving: _saving,
            onResume: _closeSave,
            onSave: _save,
            onDiscard: _discard,
          );
        } else {
          body = _recorderBody(state, online: online, spaces: spaces);
        }

        return PopScope(
          canPop: canPop,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _onBackBlocked();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            // Recording shows the (light) map under the status bar; the
            // celebration is dark; the save screen follows the theme.
            value:
                _celebrating != null ||
                    (_saveDraft != null && context.isDarkMode)
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Scaffold(
              backgroundColor: context.eco.background,
              // The save screen is its own Scaffold and handles the
              // keyboard itself; resizing here too would pad it twice.
              resizeToAvoidBottomInset: false,
              body: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: KeyedSubtree(
                  key: ValueKey(
                    _celebrating != null
                        ? 'celebrate'
                        : _saveDraft != null
                        ? 'save'
                        : 'record',
                  ),
                  child: body,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _recorderBody(
    RunState state, {
    required bool online,
    required List<GreenSpace> spaces,
  }) {
    final phase = state.phase == RunPhase.finished
        ? RunPhase.idle
        : state.phase;
    final livePace = phase == RunPhase.recording
        ? recentPaceSecondsPerKm(state.path, DateTime.now())
        : null;

    final controls = _ControlSheet(
      phase: phase,
      type: _type,
      starting: _starting,
      showGreenSpaces: _showGreenSpaces,
      onPickType: _pickType,
      onStart: _start,
      onToggleGreenSpaces: () => setState(() {
        _showGreenSpaces = !_showGreenSpaces;
        _greenHintDismissed = true;
      }),
      onPause: _pause,
      onResume: _resume,
      onFinish: _openSave,
    );

    if (_statsExpanded) {
      return Column(
        children: [
          Expanded(
            child: _FullStatsView(
              state: state,
              phase: phase,
              livePace: livePace,
              onCollapse: () => setState(() => _statsExpanded = false),
            ),
          ),
          controls,
        ],
      );
    }

    final topInset = MediaQuery.paddingOf(context).top;
    final mapTop = topInset + 56;
    const mapBottom = 300.0;
    // While recording, our own dot (a map marker) shows the smoothed
    // position, which stays put while standing still and sits on the
    // route line. Otherwise Google's own dot is shown.
    final ownPuck = phase == RunPhase.recording || phase == RunPhase.paused;
    final livePosition = ownPuck ? state.lastPosition : null;
    final showCone = _headingFresh && _coneIcon != null;

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerUp,
            child: GoogleMap(
            initialCameraPosition: _cameraAt(_fallbackTarget, zoom: 15),
            mapType: _mapType,
            polylines: _routeLines(
              state.path,
              tail: phase == RunPhase.recording ? livePosition : null,
            ),
            polygons: _greenSpacePolygons(spaces),
            markers: {
              if (state.path.isNotEmpty)
                Marker(
                  markerId: const MarkerId('start'),
                  position: state.path.first.latLng,
                  icon: BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueGreen,
                  ),
                ),
              // The blue dot, on its map position: dragging the map moves
              // it with the streets, not with the finger.
              if (livePosition != null && _dotIcon != null)
                Marker(
                  markerId: const MarkerId('me'),
                  position: livePosition,
                  icon: showCone ? _coneIcon! : _dotIcon!,
                  anchor: const Offset(0.5, 0.5),
                  // Flat: lies on the map, so the cone turns with it.
                  flat: true,
                  rotation: showCone ? _heading! : 0,
                  infoWindow: InfoWindow.noText,
                  zIndexInt: 3,
                ),
            },
            myLocationEnabled: livePosition == null,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            buildingsEnabled: true,
            // Keeps the blue dot centred in the part of the map that is
            // not covered by the stats card and the bottom sheet.
            padding: EdgeInsets.only(top: mapTop, bottom: mapBottom),
            onMapCreated: (c) {
              _map = c;
              final target = _lastFollowed;
              if (target != null) _moveCamera(target);
            },
            ),
          ),
        ),

        // Top: close, history, offline / green-space hints.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _RoundButton(
                        tooltip: 'Close',
                        icon: Icons.keyboard_arrow_down_rounded,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      if (!state.isTracking)
                        _RoundButton(
                          tooltip: 'Run history',
                          icon: Icons.history_rounded,
                          onTap: () => context.push('/runs'),
                        ),
                    ],
                  ),
                  if (!online) ...[
                    const SizedBox(height: 8),
                    const Center(child: _OfflineHint()),
                  ],
                  if (phase == RunPhase.idle &&
                      !_showGreenSpaces &&
                      !_greenHintDismissed) ...[
                    const SizedBox(height: 8),
                    Center(
                      child: _GreenSpaceHint(
                        onTap: () => setState(() {
                          _showGreenSpaces = true;
                          _greenHintDismissed = true;
                        }),
                        onClose: () =>
                            setState(() => _greenHintDismissed = true),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Bottom: map buttons, stats card, control sheet.
        Align(
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 12),
                  child: _MapButtons(
                    tilt3d: _tilt3d,
                    layersActive:
                        _mapType != MapType.normal || _showGreenSpaces,
                    onLayers: _openLayers,
                    onToggle3d: _toggle3d,
                    onRecenter: _recenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _StatsCard(
                  state: state,
                  phase: phase,
                  type: phase == RunPhase.idle ? _type : state.type,
                  gps: _gps,
                  gpsAccuracy: _gpsAccuracy,
                  livePace: livePace,
                  onEnableLocation: _enableLocation,
                  onExpand: () => setState(() => _statsExpanded = true),
                ),
              ),
              const SizedBox(height: 12),
              controls,
            ],
          ),
        ),
      ],
    );
  }
}