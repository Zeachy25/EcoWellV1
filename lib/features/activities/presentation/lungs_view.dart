import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Realistic animated lungs with true bidirectional airflow (inward on inhale,
/// outward from the alveoli through the trachea on exhale) and organic bronchial/vein trees.
class LungsView extends StatefulWidget {
  const LungsView({
    super.key,
    required this.expansion,
    this.ring,
    this.size = 240,
  });

  final Animation<double> expansion;

  /// Optional 0..1 progress ring drawn around the lungs.
  final Animation<double>? ring;
  final double size;

  @override
  State<LungsView> createState() => _LungsViewState();
}

class _LungsViewState extends State<LungsView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flowTicker;
  double _lastExpansion = 0.0;
  int _flowDirection = 0; // 1 = inhaling, -1 = exhaling, 0 = holding

  @override
  void initState() {
    super.initState();
    _lastExpansion = widget.expansion.value;
    _flowTicker = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..repeat();

    widget.expansion.addListener(_onExpansionTick);
  }

  void _onExpansionTick() {
    final current = widget.expansion.value;
    final delta = current - _lastExpansion;
    _lastExpansion = current;

    // Detect actual direction from frame-to-frame value change (works with any Curve or Tween)
    int nextDir = _flowDirection;
    if (delta > 0.0002) {
      nextDir = 1; // Expanding -> air flowing IN
    } else if (delta < -0.0002) {
      nextDir = -1; // Contracting -> air flowing OUT
    } else if (current <= 0.001 || current >= 0.999) {
      nextDir = 0; // Holding at peak or empty
    }

    if (nextDir != _flowDirection && mounted) {
      setState(() => _flowDirection = nextDir);
    }
  }

  @override
  void didUpdateWidget(covariant LungsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expansion != widget.expansion) {
      oldWidget.expansion.removeListener(_onExpansionTick);
      _lastExpansion = widget.expansion.value;
      widget.expansion.addListener(_onExpansionTick);
    }
  }

  @override
  void dispose() {
    widget.expansion.removeListener(_onExpansionTick);
    _flowTicker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          widget.expansion,
          _flowTicker,
          if (widget.ring != null) widget.ring!,
        ]),
        builder: (_, _) => CustomPaint(
          painter: _LungsPainter(
            e: widget.expansion.value,
            flowPhase: _flowTicker.value,
            flowDirection: _flowDirection,
            ringValue: widget.ring?.value,
            track: scheme.outlineVariant,
            lung: Color.lerp(scheme.primaryContainer, scheme.primary, 0.35)!,
            lungEdge: scheme.primary,
            glow: scheme.primary,
            airColor: Color.lerp(scheme.primary, Colors.white, 0.72)!,
          ),
        ),
      ),
    );
  }
}

class _LungsPainter extends CustomPainter {
  _LungsPainter({
    required this.e,
    required this.flowPhase,
    required this.flowDirection,
    required this.ringValue,
    required this.track,
    required this.lung,
    required this.lungEdge,
    required this.glow,
    required this.airColor,
  });

  final double e;
  final double flowPhase;
  final int flowDirection; // 1 = inhale, -1 = exhale, 0 = hold
  final double? ringValue;
  final Color track, lung, lungEdge, glow, airColor;

  Path _rightLung(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * .55, h * .34)
      ..cubicTo(w * .62, h * .18, w * .84, h * .22, w * .90, h * .50)
      ..cubicTo(w * .95, h * .72, w * .90, h * .86, w * .74, h * .88)
      ..cubicTo(w * .60, h * .90, w * .54, h * .78, w * .55, h * .60)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size full) {
    if (ringValue != null) {
      final r = full.width / 2 - 5;
      final center = full.center(Offset.zero);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8
          ..color = track,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -1.5708,
        6.28318 * ringValue!.clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 8
          ..color = lungEdge,
      );
    }

    final s = ringValue != null
        ? Size(full.width * .74, full.height * .74)
        : full;
    canvas.save();
    if (ringValue != null) {
      canvas.translate(full.width * .13, full.height * .13);
    }
    _paintLungs(canvas, s);
    canvas.restore();
  }

  void _paintLungs(Canvas canvas, Size s) {
    final w = s.width, h = s.height;

    // 1. Soft radial chest aura
    canvas.drawCircle(
      Offset(w / 2, h * .58),
      w * (.34 + .16 * e),
      Paint()
        ..color = glow.withValues(alpha: .10 + .18 * e)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );

    // 2. Trachea & primary bronchi
    final pipe = Paint()
      ..color = lungEdge
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * .038;
    canvas.drawLine(Offset(w / 2, h * .08), Offset(w / 2, h * .36), pipe);

    // Tracheal cartilage rings
    final ringPaint = Paint()
      ..color = airColor.withValues(alpha: 0.32)
      ..strokeWidth = w * .0055
      ..strokeCap = StrokeCap.round;
    for (double y = h * .115; y <= h * .315; y += h * .042) {
      canvas.drawLine(Offset(w * .487, y), Offset(w * .513, y), ringPaint);
    }

    final bronchi = Path()
      ..moveTo(w / 2, h * .36)
      ..quadraticBezierTo(w * .5, h * .46, w * .66, h * .52)
      ..moveTo(w / 2, h * .36)
      ..quadraticBezierTo(w * .5, h * .46, w * .34, h * .52);
    canvas.drawPath(bronchi, pipe..strokeWidth = w * .026);

    // 3. Expanding Lung Lobes + Organic Bronchial & Pulmonary Vein Trees
    final k = .92 + .18 * e;
    final c = Offset(w * .72, h * .58);

    void side(bool mirror) {
      canvas.save();
      if (mirror) {
        canvas.translate(w, 0);
        canvas.scale(-1, 1);
      }
      canvas.translate(c.dx, c.dy);
      canvas.scale(k);
      canvas.translate(-c.dx, -c.dy);

      final lungPath = _rightLung(s);

      // Translucent parenchymal tissue gradient
      canvas.drawPath(
        lungPath,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.25, -0.15),
            radius: 1.05,
            colors: [
              Color.lerp(
                lung,
                airColor,
                0.18 * e,
              )!.withValues(alpha: .78 + .14 * e),
              lung.withValues(alpha: .88),
              Color.lerp(lung, lungEdge, 0.35)!.withValues(alpha: .92),
            ],
          ).createShader(Rect.fromLTWH(0, 0, w, h)),
      );

      // Clip internal veins & bronchi strictly inside the lung contour
      canvas.save();
      canvas.clipPath(lungPath);

      // Subtle anatomical lobe fissure line
      canvas.drawPath(
        Path()
          ..moveTo(w * .56, h * .55)
          ..quadraticBezierTo(w * .74, h * .58, w * .91, h * .54),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .007
          ..color = lungEdge.withValues(alpha: .22),
      );

      // Fine oxygenated pulmonary capillary veins (warm rose-coral tint that brightens on inhale)
      _drawOrganicTree(
        canvas: canvas,
        start: Offset(w * .56, h * .53),
        angle: -0.18,
        length: w * .12,
        thickness: w * .011,
        depth: 4,
        branchSpread: 0.44,
        asymmetry: 0.08,
        color: Color.lerp(
          const Color(0xFFE11D48),
          const Color(0xFFFB7185),
          e,
        )!.withValues(alpha: 0.18 + 0.34 * e),
        drawAlveoli: false,
      );

      // Primary -> Secondary -> Tertiary Bronchial Airway Tree
      _drawOrganicTree(
        canvas: canvas,
        start: Offset(w * .55, h * .49),
        angle: 0.14,
        length: w * .115,
        thickness: w * .017,
        depth: 4,
        branchSpread: 0.46,
        asymmetry: -0.06,
        color: Color.lerp(
          Colors.white,
          airColor,
          0.5,
        )!.withValues(alpha: 0.28 + 0.48 * e),
        drawAlveoli: true,
      );

      canvas.restore();

      // Outer pleural membrane edge
      canvas.drawPath(
        lungPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .012
          ..color = lungEdge.withValues(alpha: .9),
      );

      canvas.restore();
    }

    side(true);
    side(false);

    // 4. True Bidirectional Airflow (Inward on Inhale, Outward on Exhale)
    if (flowDirection != 0) {
      _paintAirflow(canvas, s);
    }
  }

  /// Recursively draws natural curved bronchioles and capillary veins with tapered stroke widths
  void _drawOrganicTree({
    required Canvas canvas,
    required Offset start,
    required double angle,
    required double length,
    required double thickness,
    required int depth,
    required double branchSpread,
    required double asymmetry,
    required Color color,
    required bool drawAlveoli,
  }) {
    if (depth <= 0) {
      if (drawAlveoli) {
        // Tiny glowing alveolar sac cluster at terminal bronchiole tips
        canvas.drawCircle(
          start,
          thickness * (1.5 + 1.3 * e),
          Paint()..color = airColor.withValues(alpha: 0.18 + 0.65 * e),
        );
      }
      return;
    }

    final end = Offset(
      start.dx + math.cos(angle) * length,
      start.dy + math.sin(angle) * length,
    );

    // Slight organic curve along each segment
    final mid = Offset(
      (start.dx + end.dx) / 2 - math.sin(angle) * length * 0.12,
      (start.dy + end.dy) / 2 + math.cos(angle) * length * 0.12,
    );

    final segPath = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy);

    canvas.drawPath(
      segPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = thickness
        ..color = color,
    );

    final nextAlpha = (color.a * 0.88).clamp(0.05, 1.0);

    // Upper & lower child branches
    _drawOrganicTree(
      canvas: canvas,
      start: end,
      angle: angle - branchSpread + asymmetry,
      length: length * 0.76,
      thickness: thickness * 0.68,
      depth: depth - 1,
      branchSpread: branchSpread * 0.94,
      asymmetry: asymmetry,
      color: color.withValues(alpha: nextAlpha),
      drawAlveoli: drawAlveoli,
    );

    _drawOrganicTree(
      canvas: canvas,
      start: end,
      angle: angle + branchSpread + asymmetry,
      length: length * 0.78,
      thickness: thickness * 0.68,
      depth: depth - 1,
      branchSpread: branchSpread * 0.94,
      asymmetry: asymmetry,
      color: color.withValues(alpha: nextAlpha),
      drawAlveoli: drawAlveoli,
    );
  }

  void _paintAirflow(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final breathEnvelope = math.sin(e.clamp(0.0, 1.0) * math.pi);
    final intensity = (0.40 + 0.60 * breathEnvelope).clamp(0.0, 1.0);
    final isExhale = flowDirection == -1;

    // 4 multi-depth streams: upper & lower lobes on both left & right lungs
    final streamSpecs = [
      (side: -1.0, lane: -0.7, endX: 0.27, endY: 0.44), // Left upper lobe
      (side: -1.0, lane: -0.25, endX: 0.25, endY: 0.66), // Left lower lobe
      (side: 1.0, lane: 0.7, endX: 0.27, endY: 0.44), // Right upper lobe
      (side: 1.0, lane: 0.25, endX: 0.25, endY: 0.66), // Right lower lobe
    ];

    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    final corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final dotPaint = Paint()..style = PaintingStyle.fill;

    for (int sIdx = 0; sIdx < streamSpecs.length; sIdx++) {
      final spec = streamSpecs[sIdx];
      final topX = w * 0.5 + spec.lane * w * 0.011;
      final splitY = h * 0.36;
      final bronchusX = w * 0.5 + spec.side * w * 0.14;
      final bronchusY = h * 0.49;
      final lobeX = w * 0.5 + spec.side * w * (spec.endX + 0.04 * e);
      final lobeY = h * (spec.endY + 0.03 * e);

      final Path path;
      if (!isExhale) {
        path = Path()
          ..moveTo(topX, h * 0.01)
          ..lineTo(topX, splitY)
          ..quadraticBezierTo(
            w * 0.5 + spec.side * w * 0.02,
            h * 0.45,
            bronchusX,
            bronchusY,
          )
          ..quadraticBezierTo((bronchusX + lobeX) / 2, bronchusY, lobeX, lobeY);
      } else {
        path = Path()
          ..moveTo(lobeX, lobeY)
          ..quadraticBezierTo(
            (bronchusX + lobeX) / 2,
            bronchusY,
            bronchusX,
            bronchusY,
          )
          ..quadraticBezierTo(
            w * 0.5 + spec.side * w * 0.02,
            h * 0.45,
            topX,
            splitY,
          )
          ..lineTo(topX, h * 0.01);
      }

      final metric = path.computeMetrics().first;
      final len = metric.length;
      final streakLen = len * 0.18;

      const streakCount = 2;
      for (int i = 0; i < streakCount; i++) {
        final p = (flowPhase + (i / streakCount) + (sIdx * 0.23)) % 1.0;

        final edgeFade = math.sin(p * math.pi);
        final alpha = (edgeFade * intensity).clamp(0.0, 1.0);
        if (alpha <= 0.02) continue;

        final leadDist = p * len;
        final tailDist = (leadDist - streakLen).clamp(0.0, len);

        if (leadDist > tailDist) {
          final segment = metric.extractPath(tailDist, leadDist);

          canvas.drawPath(
            segment,
            glowPaint
              ..strokeWidth = w * 0.019
              ..color =
                  (isExhale
                          ? Color.lerp(airColor, const Color(0xFF99F6E4), 0.45)!
                          : airColor)
                      .withValues(alpha: 0.42 * alpha),
          );

          canvas.drawPath(
            segment,
            corePaint
              ..strokeWidth = w * 0.007
              ..color = Colors.white.withValues(alpha: 0.88 * alpha),
          );
        }

        final tangent = metric.getTangentForOffset(leadDist.clamp(0.0, len));
        if (tangent != null) {
          canvas.drawCircle(
            tangent.position,
            w * 0.011,
            dotPaint..color = Colors.white.withValues(alpha: 0.95 * alpha),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_LungsPainter old) =>
      old.e != e ||
      old.flowPhase != flowPhase ||
      old.flowDirection != flowDirection ||
      old.ringValue != ringValue ||
      old.lung != lung;
}
