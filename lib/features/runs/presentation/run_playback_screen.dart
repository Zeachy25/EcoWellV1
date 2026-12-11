import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/utils/format.dart';
import '../domain/run_models.dart';
import '../domain/run_route.dart';
import 'run_map_markers.dart';
import 'run_map_styles.dart';

/// "Play route": a tilted dark map follows a dot along the saved run while
/// the line behind it lights up and distance, time and pace count up. At
/// the end the camera lifts to show the whole route.
class RunPlaybackScreen extends StatefulWidget {
  const RunPlaybackScreen({super.key, required this.record});

  final RunRecord record;

  @override
  State<RunPlaybackScreen> createState() => _RunPlaybackScreenState();
}

class _RunPlaybackScreenState extends State<RunPlaybackScreen>
    with SingleTickerProviderStateMixin {
  late final RunTimeline? _timeline = RunTimeline.of(widget.record);

  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: _baseDuration,
  );

  GoogleMapController? _map;
  RunMarkerIcons? _icons;
  bool _started = false;
  int _speed = 1;

  /// Camera follows the dot (tilted) or shows the whole route (flat).
  bool _following = true;

  /// What the map currently shows; updated about 15 times a second so the
  /// map plugin is not flooded, while the numbers update every frame.
  RoutePosition? _shown;
  DateTime _lastMapUpdate = DateTime.fromMillisecondsSinceEpoch(0);
  double _bearing = 0;

  /// About 10 s plus 2 s per km, at most 24 s, at 1x.
  Duration get _baseDuration {
    final km = (_timeline?.totalMeters ?? 0) / 1000;
    final ms = (10000 + km * 2000).clamp(10000, 24000).round();
    return Duration(milliseconds: ms);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    unawaited(
      RunMarkerIcons.load(ratio).then((icons) {
        if (mounted) setState(() => _icons = icons);
      }),
    );
    final timeline = _timeline;
    if (timeline != null) _shown = timeline.at(0);
    if (MediaQuery.disableAnimationsOf(context) && timeline != null) {
      // No moving camera: show the whole route, play only on request.
      _following = false;
      _play.value = 1;
      _shown = timeline.at(1);
    }
    // Listeners only now, so setting the value above does not call back
    // into setState during the first build.
    _play
      ..addListener(_onTick)
      ..addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  Future<void> _onMapCreated(GoogleMapController map) async {
    _map = map;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    if (_following) {
      _moveFollowCamera(force: true);
      unawaited(_play.forward());
    } else {
      unawaited(_showOverview());
    }
  }

  void _onTick() {
    final timeline = _timeline;
    if (timeline == null) return;
    final now = DateTime.now();
    if (now.difference(_lastMapUpdate) < const Duration(milliseconds: 66) &&
        _play.isAnimating) {
      return;
    }
    _lastMapUpdate = now;
    setState(() => _shown = timeline.at(_play.value));
    if (_following) _moveFollowCamera();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _following) {
      unawaited(HapticFeedback.lightImpact());
      unawaited(_showOverview());
    }
  }

  void _moveFollowCamera({bool force = false}) {
    final timeline = _timeline;
    final map = _map;
    if (timeline == null || map == null) return;
    final here = timeline.at(_play.value);
    // Face where the route goes next, turning gently.
    final ahead = timeline.at(math.min(1, _play.value + 0.02)).point;
    if (ahead != here.point) {
      final target = _bearingBetween(here.point, ahead);
      _bearing = force ? target : _lerpAngle(_bearing, target, 0.12);
    }
    unawaited(
      map
          .moveCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: here.point,
                zoom: 17,
                tilt: 55,
                bearing: _bearing,
              ),
            ),
          )
          .catchError((Object e) => logDebug('Playback camera: $e')),
    );
  }

  Future<void> _showOverview() async {
    final timeline = _timeline;
    final map = _map;
    if (timeline == null || map == null) return;
    setState(() => _following = false);
    try {
      // Flatten first, then fit: bounds are worked out on a flat map.
      final center = timeline.at(0.5).point;
      await map.moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: center, zoom: 15),
        ),
      );
      await map.animateCamera(
        CameraUpdate.newLatLngBounds(routeBounds(timeline.points), 64),
      );
    } catch (e) {
      logDebug('Playback overview: $e');
    }
  }

  void _togglePlay() {
    if (_play.isAnimating) {
      _play.stop();
      setState(() {});
      return;
    }
    if (_play.value >= 1) _play.value = 0;
    setState(() => _following = true);
    _moveFollowCamera(force: true);
    unawaited(_play.forward());
  }

  void _restart() {
    _play.value = 0;
    setState(() => _following = true);
    _moveFollowCamera(force: true);
    unawaited(_play.forward());
  }

  void _scrub(double v) {
    _play.stop();
    _play.value = v;
    if (!_following) setState(() => _following = true);
    _moveFollowCamera(force: true);
  }

  void _cycleSpeed() {
    setState(() => _speed = _speed == 1 ? 2 : (_speed == 2 ? 4 : 1));
    _play.duration = _baseDuration * (1 / _speed);
    if (_play.isAnimating) unawaited(_play.forward());
  }

  // ---- map content ---------------------------------------------------------

  Set<Polyline> _polylines(RunTimeline timeline, RoutePosition shown) {
    final done = timeline.pathTo(shown);
    final lines = <Polyline>{
      Polyline(
        polylineId: const PolylineId('all'),
        points: timeline.points,
        width: 4,
        color: const Color(0xFF2C5A45),
        patterns: [PatternItem.dot, PatternItem.gap(10)],
        zIndex: 1,
      ),
      if (done.length >= 2)
        Polyline(
          polylineId: const PolylineId('glow'),
          points: done,
          width: 16,
          color: runGreenBright.withValues(alpha: 0.3),
          jointType: JointType.round,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          zIndex: 2,
        ),
    };
    // Google Maps has no gradient lines, so the walked part is drawn in
    // pieces going from teal through green to lime.
    const pieces = 8;
    final count = done.length;
    if (count >= 2) {
      for (var k = 0; k < pieces; k++) {
        final from = (k * (count - 1) / pieces).floor();
        final to = math.min(count - 1, ((k + 1) * (count - 1) / pieces).ceil());
        if (to <= from) continue;
        lines.add(
          Polyline(
            polylineId: PolylineId('done$k'),
            points: done.sublist(from, to + 1),
            width: 6,
            color: _gradientAt(
              (k + 0.5) / pieces * (shown.meters / timeline.totalMeters),
            ),
            jointType: JointType.round,
            startCap: Cap.roundCap,
            endCap: Cap.roundCap,
            zIndex: 3,
          ),
        );
      }
    }
    return lines;
  }

  Set<Marker> _markers(RunTimeline timeline, RoutePosition shown) {
    final icons = _icons;
    if (icons == null) return const {};
    return {
      Marker(
        markerId: const MarkerId('start'),
        position: timeline.points.first,
        icon: icons.start,
        anchor: const Offset(0.5, 0.5),
        flat: true,
      ),
      if (_play.value >= 1)
        Marker(
          markerId: const MarkerId('finish'),
          position: timeline.points.last,
          icon: icons.finish,
          anchor: const Offset(0.5, 0.5),
        )
      else
        Marker(
          markerId: const MarkerId('dot'),
          position: shown.point,
          icon: icons.dot,
          anchor: const Offset(0.5, 0.5),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final timeline = _timeline;
    final shown = _shown;
    if (timeline == null || shown == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Text('No GPS route was recorded for this run.'),
        ),
      );
    }

    final r = widget.record;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: runNight,
        body: Stack(
          children: [
            Positioned.fill(
              child: GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: timeline.points.first,
                  zoom: 17,
                  tilt: 55,
                ),
                style: runDarkMapStyle,
                polylines: _polylines(timeline, shown),
                markers: _markers(timeline, shown),
                onMapCreated: (m) => unawaited(_onMapCreated(m)),
                // Free to look around once the route is shown whole.
                scrollGesturesEnabled: !_following,
                zoomGesturesEnabled: !_following,
                rotateGesturesEnabled: false,
                tiltGesturesEnabled: false,
                zoomControlsEnabled: false,
                myLocationButtonEnabled: false,
                mapToolbarEnabled: false,
                compassEnabled: false,
                buildingsEnabled: false,
              ),
            ),
            // Shade behind the numbers so they read on any map.
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 280,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xF20B2318), Color(0x000B2318)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const SizedBox(width: 16),
                      Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Close',
                          onPressed: () => context.pop(),
                          icon: const Icon(Icons.close, color: runForest),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.eco, color: runGreenBright, size: 18),
                                SizedBox(width: 6),
                                Text(
                                  'EcoWell',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${r.displayTitle} · '
                              '${formatShortDate(r.startedAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFB5D5C4),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 64),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AnimatedBuilder(
                    animation: _play,
                    builder: (context, _) =>
                        _LiveStats(position: timeline.at(_play.value)),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: _Controls(
                progress: _play,
                playing: _play.isAnimating,
                speed: _speed,
                onToggle: _togglePlay,
                onRestart: _restart,
                onScrub: _scrub,
                onSpeed: _cycleSpeed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveStats extends StatelessWidget {
  const _LiveStats({required this.position});

  final RoutePosition position;

  @override
  Widget build(BuildContext context) {
    final secs = position.seconds.round();
    final pace = paceSecondsPerKm(position.meters, secs);
    Widget stat(String label, String value, String unit) => Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFFB5D5C4), fontSize: 12),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                height: 1.15,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Text(
            unit,
            style: const TextStyle(color: Color(0xFFB5D5C4), fontSize: 12),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          stat('Distance', formatKm(position.meters), 'km'),
          // Moving time, the same time the average pace uses.
          stat('Moving', formatTimer(secs), 'time'),
          // Average so far; "-" for the first few metres.
          stat('Pace', pace == null ? '-' : formatPace(pace), '/km'),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.progress,
    required this.playing,
    required this.speed,
    required this.onToggle,
    required this.onRestart,
    required this.onScrub,
    required this.onSpeed,
  });

  final Animation<double> progress;
  final bool playing;
  final int speed;
  final VoidCallback onToggle;
  final VoidCallback onRestart;
  final ValueChanged<double> onScrub;
  final VoidCallback onSpeed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            IconButton.filled(
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: onToggle,
              style: IconButton.styleFrom(
                backgroundColor: runForest,
                foregroundColor: Colors.white,
              ),
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              tooltip: 'Replay from the start',
              onPressed: onRestart,
              icon: const Icon(Icons.replay, color: runForest),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, _) => SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: runGreen,
                    inactiveTrackColor: const Color(0xFFD5E3DA),
                    thumbColor: runForest,
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: progress.value.clamp(0.0, 1.0),
                    onChanged: onScrub,
                    semanticFormatterCallback: (v) =>
                        '${(v * 100).round()}% of the route',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: onSpeed,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                backgroundColor: const Color(0xFFE3F2EA),
                foregroundColor: runGreen,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                '${speed}x',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- small maths -------------------------------------------------------------

double _bearingBetween(LatLng a, LatLng b) {
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final y = math.sin(dLng) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Turns from [from] towards [to] by [t], the short way round.
double _lerpAngle(double from, double to, double t) {
  final diff = ((to - from + 540) % 360) - 180;
  return (from + diff * t + 360) % 360;
}

/// Teal -> green -> lime along the walked part (0..1).
Color _gradientAt(double f) {
  final x = f.clamp(0.0, 1.0);
  return x < 0.55
      ? Color.lerp(runTeal, runGreenBright, x / 0.55)!
      : Color.lerp(runGreenBright, runLime, (x - 0.55) / 0.45)!;
}
