import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_compass/flutter_compass.dart';

import '../../core/logger.dart';
import '../../core/utils/heading.dart';

// The user's blue dot with a Google-style "facing" cone, shared by the
// directions screen and Quick Run.

const puckDotSize = 20.0;
const puckBorder = 2.0;
const puckConeRadius = 48.0;
const _puckBlue = Color(0xFF1A73E8);

/// Draws the dot with its cone pointing up (screen or bitmap north),
/// centred on [center]. [halfDeg] is half the cone's opening; null draws
/// the dot alone. Used for map marker bitmaps and the overlay puck, so
/// both look the same.
void paintUserPuck(Canvas canvas, Offset center, {double? halfDeg}) {
  if (halfDeg != null) {
    final half = halfDeg * math.pi / 180;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: puckConeRadius),
      -math.pi / 2 - half,
      half * 2,
      true,
      Paint()
        ..style = PaintingStyle.fill
        ..shader = ui.Gradient.linear(
          center,
          center.translate(0, -puckConeRadius),
          [const Color(0x991A73E8), const Color(0x001A73E8)],
        ),
    );
  }
  const dotRadius = puckDotSize / 2 - puckBorder / 2;
  canvas
    ..drawCircle(center, dotRadius, Paint()..color = _puckBlue)
    ..drawCircle(
      center,
      dotRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white
        ..strokeWidth = puckBorder,
    );
}

/// The dot and cone drawn over a map whose camera follows the user. The
/// map moves under it, so it cannot shake the way a map marker does when
/// the marker and the camera update in different frames.
class UserPuck extends StatelessWidget {
  const UserPuck({super.key, required this.rotationDeg, required this.halfDeg});

  /// Cone direction relative to the screen's up (heading - map bearing).
  final double rotationDeg;
  final double? halfDeg;

  static const size = puckConeRadius * 2;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Transform.rotate(
        angle: rotationDeg * math.pi / 180,
        child: CustomPaint(
          size: const Size.square(size),
          painter: _UserPuckPainter(halfDeg),
        ),
      ),
    );
  }
}

class _UserPuckPainter extends CustomPainter {
  _UserPuckPainter(this.halfDeg);
  final double? halfDeg;

  @override
  void paint(Canvas canvas, Size size) =>
      paintUserPuck(canvas, size.center(Offset.zero), halfDeg: halfDeg);

  @override
  bool shouldRepaint(_UserPuckPainter old) => old.halfDeg != halfDeg;
}

/// A [UserPuck] that reads the compass itself: the cone points where the
/// phone points, narrower when the compass is sure, and turns smoothly.
/// Without a compass it shows [travelHeading] (e.g. the GPS direction of
/// travel), or the dot alone.
class CompassPuck extends StatefulWidget {
  const CompassPuck({super.key, this.mapBearing = 0, this.travelHeading});

  /// The map's rotation in degrees (0 = north up).
  final double mapBearing;
  final double? travelHeading;

  @override
  State<CompassPuck> createState() => _CompassPuckState();
}

class _CompassPuckState extends State<CompassPuck>
    with SingleTickerProviderStateMixin {
  StreamSubscription<CompassEvent>? _sub;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  double? _compass;
  double? _compassAccuracy;
  DateTime? _compassAt;

  double? _heading; // smoothed, drawn
  double _half = 35;

  @override
  void initState() {
    super.initState();
    _sub = FlutterCompass.events?.listen(
      (e) {
        final h = e.heading;
        if (h == null || !h.isFinite) return;
        _compass = h;
        _compassAccuracy = e.accuracy;
        _compassAt = DateTime.now();
      },
      onError: (Object e) => logDebug('Compass error: $e'),
    );
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6)
        .clamp(0.0, 0.1)
        .toDouble();
    _lastTick = elapsed;
    if (dt <= 0) return;

    final at = _compassAt;
    final age = at == null ? null : DateTime.now().difference(at);
    final fromCompass = _compass != null && age != null && age <= compassMaxAge;
    final wanted = coneHeading(
      compass: _compass,
      compassAge: age,
      routeBearing: null,
      gpsCourse: widget.travelHeading,
    );
    if (wanted == null) return;
    final wantedHalf = coneHalfAngle(
      fromCompass: fromCompass,
      accuracyDegrees: _compassAccuracy,
    );

    final current = _heading;
    if (current == null) {
      setState(() {
        _heading = wanted;
        _half = wantedHalf;
      });
      return;
    }
    final next = smoothHeading(current, wanted, dt, fromCompass ? 0.15 : 0.25);
    final nextHalf = _half + (wantedHalf - _half) * (1 - math.exp(-dt / 0.5));
    if (shortestTurn(current, next).abs() < 0.1 &&
        (nextHalf - _half).abs() < 0.1) {
      return; // nothing visible changed: no rebuild
    }
    setState(() {
      _heading = next;
      _half = nextHalf;
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = _heading;
    return UserPuck(
      rotationDeg: h == null ? 0 : h - widget.mapBearing,
      halfDeg: h == null ? null : _half,
    );
  }
}
