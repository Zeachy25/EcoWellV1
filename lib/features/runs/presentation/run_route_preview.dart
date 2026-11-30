import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'run_map_markers.dart';

/// A run's route drawn on the dark EcoWell background, without a live map:
/// cheap enough for every post in the feed and for the share composer.
///
/// [hiddenEnds] marks a route whose start and finish were cut off for
/// privacy: its ends get soft dots instead of a start ring and finish pin.
class RunRoutePreview extends StatelessWidget {
  const RunRoutePreview({
    super.key,
    required this.route,
    this.hiddenEnds = true,
  });

  final List<LatLng> route;
  final bool hiddenEnds;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: runNight,
      child: CustomPaint(
        painter: _RoutePainter(route: route, hiddenEnds: hiddenEnds),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter({required this.route, required this.hiddenEnds});

  final List<LatLng> route;
  final bool hiddenEnds;

  @override
  void paint(Canvas canvas, Size size) {
    // Faint dot grid, like the playback and "Well done" maps.
    final dot = Paint()..color = const Color(0xFF1F4D38);
    for (var y = 6.0; y < size.height; y += 14) {
      for (var x = 6.0; x < size.width; x += 14) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
    if (route.length < 2) {
      _noRoute(canvas, size);
      return;
    }

    final pts = _fit(route, size, 28);
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    final bounds = path.getBounds().inflate(8);
    canvas
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = runGreenBright.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..shader = const LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [runTeal, runGreenBright, runLime],
            stops: [0, 0.55, 1],
          ).createShader(bounds),
      );

    if (hiddenEnds) {
      for (final p in [pts.first, pts.last]) {
        canvas.drawCircle(p, 4, Paint()..color = Colors.white70);
      }
    } else {
      canvas
        ..drawCircle(pts.first, 6, Paint()..color = runNight)
        ..drawCircle(
          pts.first,
          6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..color = runTeal,
        )
        ..drawCircle(pts.last, 8, Paint()..color = runLime);
    }
  }

  void _noRoute(Canvas canvas, Size size) {
    final text = TextPainter(
      text: const TextSpan(
        text: 'Route hidden',
        style: TextStyle(color: Color(0xFFB5D5C4), fontSize: 13),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      Offset((size.width - text.width) / 2, (size.height - text.height) / 2),
    );
  }

  /// Web Mercator fit of [route] into [size] minus [pad] on each side.
  static List<Offset> _fit(List<LatLng> route, Size size, double pad) {
    double my(double lat) {
      final s = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
      return 0.5 * math.log((1 + s) / (1 - s));
    }

    double mx(double lng) => lng * math.pi / 180;

    var x0 = double.infinity, x1 = -double.infinity;
    var y0 = double.infinity, y1 = -double.infinity;
    for (final p in route) {
      final x = mx(p.longitude), y = my(p.latitude);
      x0 = math.min(x0, x);
      x1 = math.max(x1, x);
      y0 = math.min(y0, y);
      y1 = math.max(y1, y);
    }
    final w = math.max(x1 - x0, 1e-7);
    final h = math.max(y1 - y0, 1e-7);
    final boxW = size.width - 2 * pad;
    final boxH = size.height - 2 * pad;
    final scale = math.min(boxW / w, boxH / h);
    final dx = pad + (boxW - w * scale) / 2;
    final dy = pad + (boxH - h * scale) / 2;
    return [
      for (final p in route)
        Offset(dx + (mx(p.longitude) - x0) * scale,
            dy + (y1 - my(p.latitude)) * scale),
    ];
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.route != route || old.hiddenEnds != hiddenEnds;
}
