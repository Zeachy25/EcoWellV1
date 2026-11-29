import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';

/// A small flat-style lungs icon (coral lobes, red airways, trachea with
/// two bands) that slowly "breathes": the lobes swell and settle in a loop.
class AnimatedLungsIcon extends StatefulWidget {
  const AnimatedLungsIcon({super.key, this.size = 52, this.animate = true});

  final double size;
  final bool animate;

  @override
  State<AnimatedLungsIcon> createState() => _AnimatedLungsIconState();
}

class _AnimatedLungsIconState extends State<AnimatedLungsIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  late final Animation<double> _e =
      CurvedAnimation(parent: _c, curve: Curves.easeInOut);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.animate && !MediaQuery.of(context).disableAnimations) {
      _c.repeat(reverse: true);
    } else {
      _c.value = .5;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * .14),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.eco.pinkLight,
        ),
        child: RepaintBoundary(
          child: CustomPaint(painter: _LungsIconPainter(_e)),
        ),
      ),
    );
  }
}

class _LungsIconPainter extends CustomPainter {
  _LungsIconPainter(this.e) : super(repaint: e);

  final Animation<double> e;

  static const _light = Color(0xFFFF858D);
  static const _dark = Color(0xFFFF6B75);
  static const _vein = Color(0xFFFF4B5C);
  static const _band = Color(0xFFEAF6FB);

  Path _lobe(double w, double h) => Path()
    ..moveTo(.58 * w, .30 * h)
    ..cubicTo(.60 * w, .18 * h, .74 * w, .16 * h, .82 * w, .24 * h)
    ..cubicTo(.92 * w, .34 * h, .97 * w, .60 * h, .94 * w, .80 * h)
    ..cubicTo(.92 * w, .92 * h, .78 * w, .95 * h, .66 * w, .90 * h)
    ..cubicTo(.58 * w, .86 * h, .56 * w, .70 * h, .58 * w, .52 * h)
    ..close();

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final k = .94 + .12 * e.value; // lobes swell ~12% over a breath

    void side(bool mirror) {
      c.save();
      if (mirror) {
        c.translate(w, 0);
        c.scale(-1, 1);
      }
      final center = Offset(.76 * w, .58 * h);
      c.translate(center.dx, center.dy);
      c.scale(k);
      c.translate(-center.dx, -center.dy);

      final p = _lobe(w, h);
      c.drawPath(p, Paint()..color = _dark);
      c.save(); // lighter body leaves a darker crescent on the outer edge
      c.clipPath(p);
      c.translate(-.04 * w, 0);
      c.drawPath(p, Paint()..color = _light);
      c.restore();

      final vein = Paint()
        ..color = _vein
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = .026 * w;
      c.drawPath(
        Path()
          ..moveTo(.64 * w, .50 * h)
          ..quadraticBezierTo(.72 * w, .58 * h, .76 * w, .70 * h)
          ..quadraticBezierTo(.78 * w, .80 * h, .70 * w, .88 * h)
          ..moveTo(.72 * w, .60 * h)
          ..lineTo(.86 * w, .55 * h)
          ..moveTo(.76 * w, .72 * h)
          ..lineTo(.86 * w, .76 * h)
          ..moveTo(.66 * w, .46 * h)
          ..quadraticBezierTo(.76 * w, .40 * h, .84 * w, .36 * h),
        vein,
      );
      c.restore();
    }

    side(true);
    side(false);

    // Main bronchi and trachea stay still.
    c.drawPath(
      Path()
        ..moveTo(.5 * w, .30 * h)
        ..lineTo(.5 * w, .36 * h)
        ..quadraticBezierTo(.5 * w, .44 * h, .66 * w, .50 * h)
        ..moveTo(.5 * w, .36 * h)
        ..quadraticBezierTo(.5 * w, .44 * h, .34 * w, .50 * h),
      Paint()
        ..color = _vein
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = .034 * w,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(.455 * w, .04 * h, .09 * w, .30 * h),
          Radius.circular(.04 * w)),
      Paint()..color = _vein,
    );
    for (final y in [.07, .19]) {
      c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(.435 * w, y * h, .13 * w, .06 * h),
            Radius.circular(.02 * w)),
        Paint()..color = _band,
      );
    }
  }

  @override
  bool shouldRepaint(_LungsIconPainter old) => false;
}