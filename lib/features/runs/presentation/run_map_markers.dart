import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Route colours shared by the run details and playback maps.
const runTeal = Color(0xFF2EC4B6);
const runGreen = Color(0xFF22A06B);
const runGreenBright = Color(0xFF3DD68C);
const runLime = Color(0xFFC6F36B);
const runCasing = Color(0xFF0F5C3A);
const runForest = Color(0xFF143D2B);
const runNight = Color(0xFF0F2A1E);

/// Start ring, finish leaf and the moving dot, drawn once as small images.
class RunMarkerIcons {
  const RunMarkerIcons({
    required this.start,
    required this.finish,
    required this.dot,
  });

  final BitmapDescriptor start;
  final BitmapDescriptor finish;
  final BitmapDescriptor dot;

  static Future<RunMarkerIcons> load(double pixelRatio) async {
    final results = await Future.wait([
      _draw(22, pixelRatio, (c, s) {
        final o = Offset(s / 2, s / 2);
        c
          ..drawCircle(o, s / 2 - 2, Paint()..color = Colors.white)
          ..drawCircle(
            o,
            s / 2 - 4,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4
              ..color = runGreen,
          );
      }),
      _draw(30, pixelRatio, (c, s) {
        final o = Offset(s / 2, s / 2);
        c
          ..drawCircle(o, s / 2, Paint()..color = Colors.white)
          ..drawCircle(o, s / 2 - 3, Paint()..color = runForest)
          ..drawPath(_leaf(o, 6.5), Paint()..color = runLime);
      }),
      _draw(26, pixelRatio, (c, s) {
        final o = Offset(s / 2, s / 2);
        c
          ..drawCircle(o, s / 2, Paint()..color = Colors.white)
          ..drawCircle(o, s / 2 - 3.5, Paint()..color = runLime);
      }),
    ]);
    return RunMarkerIcons(
      start: results[0],
      finish: results[1],
      dot: results[2],
    );
  }

  static Path _leaf(Offset c, double r) => Path()
    ..moveTo(c.dx - r, c.dy + r)
    ..cubicTo(c.dx - r, c.dy - r * 0.3, c.dx - r * 0.3, c.dy - r, c.dx + r,
        c.dy - r)
    ..cubicTo(c.dx + r, c.dy + r * 0.3, c.dx + r * 0.3, c.dy + r, c.dx - r,
        c.dy + r)
    ..close();

  /// Paints a [size] x [size] logical-pixel icon at the screen's density.
  static Future<BitmapDescriptor> _draw(
    double size,
    double pixelRatio,
    void Function(Canvas canvas, double size) paint,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    paint(canvas, size);
    final px = (size * pixelRatio).ceil();
    final image = await recorder.endRecording().toImage(px, px);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      width: size,
      height: size,
    );
  }
}
