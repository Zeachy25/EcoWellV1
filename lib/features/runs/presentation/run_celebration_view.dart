import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../domain/run_models.dart';
import 'run_map_styles.dart';

/// The "Well done" screen after a Quick Run is saved.
///
/// The top half is a dark green map of the run: the route draws itself from
/// the start ring to a leaf at the finish, with a numbered dot at each
/// kilometre. A panel then slides up with the headline and the run's numbers.
/// "Share this run" opens the post composer with the run attached; "Done"
/// closes the screen.
class RunCelebrationView extends StatefulWidget {
  const RunCelebrationView({
    super.key,
    required this.record,
    required this.onDone,
    required this.onShare,
  });

  final RunRecord record;
  final VoidCallback onDone;
  final VoidCallback onShare;

  @override
  State<RunCelebrationView> createState() => _RunCelebrationViewState();
}

class _RunCelebrationViewState extends State<RunCelebrationView>
    with TickerProviderStateMixin {
  /// The whole entrance, 0..1 over 2.6 s (timings below are in seconds).
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  /// The finish pin's soft pulse, started once the pin is in.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  late final List<LatLng> _points = _simplify(
    [for (final p in widget.record.path) p.latLng],
  );
  late final List<_KmMark> _kmMarks = _kilometreMarks(_points);

  /// The map's area on screen, once the camera has settled. Until then the
  /// route is fitted to the same box the camera is asked to show.
  LatLngBounds? _visible;
  bool _mapReady = false;
  bool _started = false;
  bool _reduceMotion = false;

  static const _routePadding = EdgeInsets.all(40);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _c.value = 1;
    } else {
      unawaited(
        _c.forward().whenComplete(() {
          if (mounted) unawaited(_pulse.repeat());
        }),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _pulse.dispose();
    super.dispose();
  }

  /// [begin]..[end] in seconds of the 2.6 s entrance, with [curve].
  Animation<double> _at(
    double begin,
    double end, [
    Curve curve = Curves.easeOut,
  ]) => CurvedAnimation(
        parent: _c,
        curve: Interval(begin / 2.6, end / 2.6, curve: curve),
      );

  /// Frames the run, then reads back exactly what the map shows so the
  /// route can be drawn on top of the same streets. If any of this fails
  /// (no Play services, no network), the map simply stays hidden.
  Future<void> _onMapCreated(GoogleMapController map) async {
    try {
      await map.moveCamera(
        CameraUpdate.newLatLngBounds(_framing(_points), _routePadding.left),
      );
      // Let the move settle before asking what is on screen.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final region = await map.getVisibleRegion();
      if (!mounted) return;
      setState(() {
        _visible = region;
        _mapReady = true;
      });
    } catch (_) {
      // Keep the dot grid; the route is still drawn on it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final eco = context.eco;
    final hasRoute = _points.length >= 2;

    final mapIn = _at(0, 0.9, Curves.easeOutCubic);
    final draw = _at(0.3, 1.6, Curves.easeInOutCubic);
    final pinIn = _at(1.5, 2.0, Curves.easeOutBack);
    final sheetIn = _at(1.2, 1.9, Curves.easeOutCubic);

    return ColoredBox(
        color: _mapBackground,
        child: LayoutBuilder(
          builder: (context, box) {
            final mapHeight = math.max(260.0, box.maxHeight * 0.48);
            return Stack(
              children: [
                // ---- map and route ------------------------------------
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: mapHeight,
                  child: FadeTransition(
                    opacity: mapIn,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.06),
                        end: Offset.zero,
                      ).animate(mapIn),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const CustomPaint(painter: _DotsPainter()),
                          if (hasRoute)
                            // Shown only once tiles are in, so a slow or
                            // offline map never flashes grey: the dots and
                            // the route are enough on their own.
                            AnimatedOpacity(
                              opacity: _mapReady ? 1 : 0,
                              duration: const Duration(milliseconds: 400),
                              child: IgnorePointer(
                                child: GoogleMap(
                                  initialCameraPosition: CameraPosition(
                                    target: _boundsCenter(_framing(_points)),
                                    zoom: 15,
                                  ),
                                  style: runDarkMapStyle,
                                  onMapCreated: (m) =>
                                      unawaited(_onMapCreated(m)),
                                  zoomControlsEnabled: false,
                                  zoomGesturesEnabled: false,
                                  scrollGesturesEnabled: false,
                                  rotateGesturesEnabled: false,
                                  tiltGesturesEnabled: false,
                                  myLocationButtonEnabled: false,
                                  mapToolbarEnabled: false,
                                  compassEnabled: false,
                                  buildingsEnabled: false,
                                ),
                              ),
                            ),
                          if (hasRoute)
                            AnimatedBuilder(
                              animation: Listenable.merge([_c, _pulse]),
                              builder: (context, _) => CustomPaint(
                                painter: _RoutePainter(
                                  points: _points,
                                  kmMarks: _kmMarks,
                                  visible: _visible,
                                  padding: _routePadding,
                                  drawn: draw.value,
                                  pin: pinIn.value,
                                  pulse: _reduceMotion ? 0 : _pulse.value,
                                ),
                              ),
                            )
                          else
                            Center(
                              child: ScaleTransition(
                                scale: pinIn,
                                child: const _LeafBadge(size: 72),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                // ---- labels on the map ----------------------------------
                Positioned(
                  left: 20,
                  right: 20,
                  top: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: FadeTransition(
                        opacity: _at(0.4, 0.85),
                        child: Row(
                          children: [
                            Flexible(
                              child: _MapTag(
                                text: '${r.displayTitle} · saved'.toUpperCase(),
                                color: Colors.white,
                                letterSpacing: 1.1,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _MapTag(
                              text: '${formatKm(r.distanceMeters)} km',
                              color: _lime,
                              icon: Icons.route,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // ---- panel ---------------------------------------------
                Positioned(
                  left: 0,
                  right: 0,
                  top: mapHeight - 28,
                  bottom: 0,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(sheetIn),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: eco.surface,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(32),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: _Panel(
                          record: r,
                          fadeUp: _fadeUp,
                          onShare: widget.onShare,
                          onDone: widget.onDone,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
    );
  }

  /// Fades and lifts [child] in between [begin] and [end] seconds.
  Widget _fadeUp(double begin, double end, Widget child) {
    final a = _at(begin, end);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(a),
        child: child,
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.record,
    required this.fadeUp,
    required this.onShare,
    required this.onDone,
  });

  final RunRecord record;
  final Widget Function(double begin, double end, Widget child) fadeUp;
  final VoidCallback onShare;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final pace = record.avgPaceSecondsPerKm;
    final rows = [
      ('Distance', '${formatKm(record.distanceMeters)} km'),
      ('Time', formatTimer(record.durationSeconds)),
      if (record.shownMovingSeconds case final moving?)
        ('Moving time', formatTimer(moving)),
      // Always shown; "–" when the run is too short (under 10 m) for a pace.
      ('Average pace', pace == null ? '–' : '${formatPace(pace)} /km'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 30, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          fadeUp(
            1.6,
            2.05,
            Text(
              'You moved, you breathed.\nWell done.',
              style: TextStyle(
                fontSize: 30,
                height: 1.15,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: eco.greenInk,
              ),
            ),
          ),
          const SizedBox(height: 18),
          fadeUp(
            1.8,
            2.25,
            Column(
              children: [
                for (var i = 0; i < rows.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      border: i < rows.length - 1
                          ? Border(bottom: BorderSide(color: eco.cardBorder))
                          : null,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            rows[i].$1,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: eco.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          rows[i].$2,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: eco.greenInk,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          fadeUp(
            2.0,
            2.6,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: onShare,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.ios_share),
                  label: Text(
                    record.type == RunActivityType.walk
                        ? 'Share this walk'
                        : 'Share this run',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: onDone,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: eco.accent,
                    side: BorderSide(color: eco.cardBorder, width: 1.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A dark see-through tag on the map.
class _MapTag extends StatelessWidget {
  const _MapTag({
    required this.text,
    required this.color,
    this.icon,
    this.letterSpacing = 0,
  });

  final String text;
  final Color color;
  final IconData? icon;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: _mapBackground.withValues(alpha: 0.85),
        border: Border.all(color: const Color(0xFF24503B)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: letterSpacing,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown instead of a route when the run has no usable GPS path.
class _LeafBadge extends StatelessWidget {
  const _LeafBadge({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: _lime),
      child: Icon(Icons.eco, color: _mapBackground, size: size * 0.45),
    );
  }
}

// ---- drawing ---------------------------------------------------------------

const _mapBackground = Color(0xFF0F2A1E);
const _teal = Color(0xFF2EC4B6);
const _green = Color(0xFF3DD68C);
const _lime = Color(0xFFC6F36B);

/// The faint dot grid behind the map (and instead of it, while tiles load
/// or when offline).
class _DotsPainter extends CustomPainter {
  const _DotsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF1F4D38);
    for (var y = 2.0; y < size.height; y += 14) {
      for (var x = 2.0; x < size.width; x += 14) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => false;
}

/// The route with its glow, kilometre dots, start ring and finish pin.
class _RoutePainter extends CustomPainter {
  _RoutePainter({
    required this.points,
    required this.kmMarks,
    required this.visible,
    required this.padding,
    required this.drawn,
    required this.pin,
    required this.pulse,
  });

  final List<LatLng> points;

  /// Each kilometre dot: where it is and how far along the run.
  final List<_KmMark> kmMarks;

  /// The map's visible area, or null to fit the route inside [padding].
  final LatLngBounds? visible;
  final EdgeInsets padding;

  /// How much of the line is drawn, 0..1.
  final double drawn;

  /// The finish pin's scale, 0..1 (overshoots a little).
  final double pin;

  /// The pulse ring, 0..1, repeating.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final project = _projector(size);
    final screen = [for (final p in points) project(p)];

    final path = Path()..moveTo(screen.first.dx, screen.first.dy);
    for (final o in screen.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    final List<ui.PathMetric> metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(0, (sum, m) => sum + m.length);
    final partial = Path();
    var left = total * drawn.clamp(0.0, 1.0);
    for (final m in metrics) {
      if (left <= 0) break;
      partial.addPath(m.extractPath(0, math.min(left, m.length)), Offset.zero);
      left -= m.length;
    }

    final bounds = path.getBounds();
    final gradient = const LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: [_teal, _green, _lime],
      stops: [0, 0.55, 1],
    ).createShader(bounds.inflate(8));

    // Glow, then the line itself.
    canvas
      ..drawPath(
        partial,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _green.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      )
      ..drawPath(
        partial,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..shader = gradient,
      );

    // A numbered dot at each kilometre, once the line has passed it.
    for (final mark in kmMarks) {
      final shown = ((drawn - mark.fraction) / 0.06).clamp(0.0, 1.0);
      if (shown <= 0) continue;
      _kmDot(
        canvas,
        project(mark.point),
        '${mark.km}',
        Curves.easeOutBack.transform(shown),
      );
    }

    // Start ring.
    canvas
      ..drawCircle(screen.first, 7, Paint()..color = _mapBackground)
      ..drawCircle(
        screen.first,
        7,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = _teal,
      );

    // Finish: pulse ring, lime pin, leaf.
    if (pin <= 0) return;
    final end = screen.last;
    if (pulse > 0) {
      canvas.drawCircle(
        end,
        14 * (1 + 1.6 * pulse),
        Paint()..color = _lime.withValues(alpha: 0.5 * (1 - pulse)),
      );
    }
    canvas
      ..save()
      ..translate(end.dx, end.dy)
      ..scale(pin)
      ..drawCircle(Offset.zero, 16, Paint()..color = _lime)
      ..drawPath(
        Path()
          ..moveTo(-7, 6)
          ..cubicTo(-7, -2, -2, -6, 7, -6)
          ..cubicTo(7, 2, 2, 6, -7, 6)
          ..close(),
        Paint()..color = _mapBackground,
      )
      ..restore();
  }

  void _kmDot(Canvas canvas, Offset at, String label, double scale) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale)
      ..drawCircle(Offset.zero, 9, Paint()..color = _mapBackground)
      ..drawCircle(
        Offset.zero,
        9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _green,
      );
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    canvas.restore();
  }

  /// LatLng -> pixels: Web Mercator, so it matches Google's map exactly.
  Offset Function(LatLng) _projector(Size size) {
    double mercY(double lat) {
      final s = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
      return 0.5 * math.log((1 + s) / (1 - s));
    }

    double mercX(double lng) => lng * math.pi / 180;

    final region = visible;
    if (region != null) {
      // The map's own corners -> the canvas's corners.
      final x0 = mercX(region.southwest.longitude);
      final x1 = mercX(region.northeast.longitude);
      final y0 = mercY(region.northeast.latitude);
      final y1 = mercY(region.southwest.latitude);
      return (p) => Offset(
        (mercX(p.longitude) - x0) / (x1 - x0) * size.width,
        (y0 - mercY(p.latitude)) / (y0 - y1) * size.height,
      );
    }

    // Before the map has settled: fit the route inside the padded box.
    final b = _framing(points);
    final x0 = mercX(b.southwest.longitude);
    final x1 = mercX(b.northeast.longitude);
    final yTop = mercY(b.northeast.latitude);
    final yBottom = mercY(b.southwest.latitude);
    final box = padding.deflateRect(Offset.zero & size);
    final w = math.max(x1 - x0, 1e-9);
    final h = math.max(yTop - yBottom, 1e-9);
    final scale = math.min(box.width / w, box.height / h);
    final dx = box.left + (box.width - w * scale) / 2;
    final dy = box.top + (box.height - h * scale) / 2;
    return (p) => Offset(
      dx + (mercX(p.longitude) - x0) * scale,
      dy + (yTop - mercY(p.latitude)) * scale,
    );
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.drawn != drawn ||
      old.pin != pin ||
      old.pulse != pulse ||
      old.visible != visible;
}

// ---- route helpers -----------------------------------------------------------

LatLngBounds _boundsOf(List<LatLng> points) {
  var south = points.first.latitude;
  var north = south;
  var west = points.first.longitude;
  var east = west;
  for (final p in points) {
    south = math.min(south, p.latitude);
    north = math.max(north, p.latitude);
    west = math.min(west, p.longitude);
    east = math.max(east, p.longitude);
  }
  // A very short run still gets a street-sized view, not a 1 m one.
  const minSpan = 0.0015;
  if (north - south < minSpan) {
    final mid = (north + south) / 2;
    south = mid - minSpan / 2;
    north = mid + minSpan / 2;
  }
  if (east - west < minSpan) {
    final mid = (east + west) / 2;
    west = mid - minSpan / 2;
    east = mid + minSpan / 2;
  }
  return LatLngBounds(
    southwest: LatLng(south, west),
    northeast: LatLng(north, east),
  );
}

/// The box the camera shows: the run, with extra room on top for the tags
/// and a little below for the panel's rounded edge.
LatLngBounds _framing(List<LatLng> points) {
  final b = _boundsOf(points);
  final span = b.northeast.latitude - b.southwest.latitude;
  return LatLngBounds(
    southwest: LatLng(b.southwest.latitude - span * 0.12, b.southwest.longitude),
    northeast: LatLng(b.northeast.latitude + span * 0.3, b.northeast.longitude),
  );
}

LatLng _boundsCenter(LatLngBounds b) => LatLng(
  (b.southwest.latitude + b.northeast.latitude) / 2,
  (b.southwest.longitude + b.northeast.longitude) / 2,
);

/// Keeps at most about 400 points (every n-th, plus the last), which is
/// plenty for a preview and keeps each frame cheap.
List<LatLng> _simplify(List<LatLng> points) {
  if (points.length <= 400) return points;
  final step = (points.length / 400).ceil();
  return [
    for (var i = 0; i < points.length; i += step) points[i],
    if ((points.length - 1) % step != 0) points.last,
  ];
}

class _KmMark {
  const _KmMark(this.km, this.point, this.fraction);

  final int km;
  final LatLng point;

  /// How far along the run, 0..1 (when the drawing line reaches it).
  final double fraction;
}

/// A dot where each kilometre is passed. Long runs get one every 2, 5 or
/// 10 km so the map stays readable.
List<_KmMark> _kilometreMarks(List<LatLng> points) {
  if (points.length < 2) return const [];
  final cumulative = <double>[0];
  for (var i = 1; i < points.length; i++) {
    cumulative.add(
      cumulative.last +
          metersBetween(
            points[i - 1].latitude,
            points[i - 1].longitude,
            points[i].latitude,
            points[i].longitude,
          ),
    );
  }
  final total = cumulative.last;
  if (total < 1000) return const [];
  final km = total / 1000;
  final every = km <= 10
      ? 1
      : km <= 20
      ? 2
      : km <= 50
      ? 5
      : 10;
  final marks = <_KmMark>[];
  var i = 1;
  for (var k = every; k * 1000 < total; k += every) {
    final target = k * 1000.0;
    while (cumulative[i] < target) {
      i++;
    }
    final a = points[i - 1];
    final b = points[i];
    final span = cumulative[i] - cumulative[i - 1];
    final t = span == 0 ? 0.0 : (target - cumulative[i - 1]) / span;
    marks.add(
      _KmMark(
        k,
        LatLng(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        ),
        target / total,
      ),
    );
  }
  return marks;
}
