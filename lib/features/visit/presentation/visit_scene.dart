import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';

// The nature look shared by every screen of a visit: rolling hills under a
// rising sun (a warmer evening sky after the visit), a row of leaf stops for
// the questions, and the rounded card that sits over the scene.

/// Colors of the scene for the current theme.
class _SceneColors {
  const _SceneColors(this.sky, this.hills, this.sun);

  final Color sky;
  final List<Color> hills;
  final Color sun;

  static _SceneColors of(BuildContext context, {required bool evening}) {
    final dark = context.isDarkMode;
    final sky = switch ((dark, evening)) {
      (false, false) => const Color(0xFFEAF6EE),
      (false, true) => const Color(0xFFFCEFE3),
      (true, false) => const Color(0xFF132219),
      (true, true) => const Color(0xFF22211A),
    };
    return _SceneColors(
      sky,
      dark
          ? const [Color(0xFF1D3A2A), Color(0xFF24543B), Color(0xFF2F7A55)]
          : const [Color(0xFFCFE7D6), Color(0xFF9FD3B4), Color(0xFF5FAF85)],
      evening ? const Color(0xFFFFB27A) : const Color(0xFFFFD27A),
    );
  }
}

/// Hills, trees and a sun that rises into place when the screen opens.
/// [sunAt] is the sun's center as a fraction of the scene's size.
class NatureScene extends StatelessWidget {
  const NatureScene({
    super.key,
    required this.height,
    this.evening = false,
    this.sunAt = const Offset(0.77, 0.36),
  });

  final double height;
  final bool evening;
  final Offset sunAt;

  @override
  Widget build(BuildContext context) {
    final colors = _SceneColors.of(context, evening: evening);
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 1400),
          curve: Curves.easeOutCubic,
          builder: (context, rise, _) => CustomPaint(
            painter: _ScenePainter(colors, sunAt, rise),
          ),
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.colors, this.sunAt, this.rise);

  final _SceneColors colors;
  final Offset sunAt;

  /// 0 → 1 while the sun rises.
  final double rise;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.sky);

    final sun = Offset(w * sunAt.dx, h * sunAt.dy + (1 - rise) * 70);
    canvas.drawCircle(
      sun,
      34,
      Paint()..color = colors.sun.withValues(alpha: 0.35 + 0.6 * rise),
    );

    Path hill(double a, double b, double c, double d) => Path()
      ..moveTo(0, h * a)
      ..cubicTo(w * 0.2, h * b, w * 0.42, h * c, w * 0.6, h * d)
      ..cubicTo(w * 0.78, h * (d - 0.08), w * 0.9, h * (a - 0.06), w, h * a)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(hill(0.62, 0.45, 0.5, 0.6), Paint()..color = colors.hills[0]);
    canvas.drawPath(hill(0.78, 0.62, 0.7, 0.78), Paint()..color = colors.hills[1]);

    final trees = Paint()..color = colors.hills[2];
    for (final x in [0.1, 0.16, 0.82, 0.88]) {
      final base = Offset(w * x, h * 0.82);
      canvas.drawPath(
        Path()
          ..moveTo(base.dx - 9, base.dy)
          ..lineTo(base.dx, base.dy - 26)
          ..lineTo(base.dx + 9, base.dy)
          ..close(),
        trees,
      );
    }
    canvas.drawPath(hill(0.9, 0.8, 0.86, 0.84), trees);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.rise != rise || old.colors.sky != colors.sky || old.sunAt != sunAt;
}

/// Four leaf stops on a dashed line: one per question. Answered stops are
/// filled, the current one is larger and pops in.
class LeafProgress extends StatelessWidget {
  const LeafProgress({super.key, required this.current, this.total = 4});

  /// 1-based number of the question on screen.
  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final onAccent = context.isDarkMode ? const Color(0xFF0E1712) : Colors.white;
    return Semantics(
      label: 'Question $current of $total',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 20,
                right: 20,
                child: CustomPaint(
                  size: const Size.fromHeight(2),
                  painter: _DashPainter(eco.cardBorder),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (current - 1) / max(1, total - 1)),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    builder: (context, f, _) => FractionallySizedBox(
                      widthFactor: f,
                      child: Container(height: 2, color: eco.accent),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 1; i <= total; i++)
                    _LeafStop(
                      done: i <= current,
                      isCurrent: i == current,
                      onAccent: onAccent,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeafStop extends StatelessWidget {
  const _LeafStop({
    required this.done,
    required this.isCurrent,
    required this.onAccent,
  });

  final bool done;
  final bool isCurrent;
  final Color onAccent;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final size = isCurrent ? 34.0 : 26.0;
    return AnimatedScale(
      scale: isCurrent ? 1 : 0.92,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? eco.accent : eco.surface,
          border: Border.all(
            color: done ? eco.accent : eco.cardBorder,
            width: 2,
          ),
          boxShadow: isCurrent
              ? [BoxShadow(color: eco.mintLight, spreadRadius: 5)]
              : null,
        ),
        child: Icon(
          Icons.eco_outlined,
          size: isCurrent ? 16 : 13,
          color: done ? onAccent : eco.textTertiary,
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, 0), Offset(min(x + 5, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// The rounded card that sits over the scene.
class SceneCard extends StatelessWidget {
  const SceneCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 20, 18, 20),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(28),
        border: context.isDarkMode ? Border.all(color: eco.cardBorder) : null,
        boxShadow: eco.cardShadow,
      ),
      child: child,
    );
  }
}

/// Fades and slides [child] up once, after [delay]. Used to stagger lists.
class FadeUp extends StatelessWidget {
  const FadeUp({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final total = delay + const Duration(milliseconds: 420);
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      builder: (context, t, child) {
        final v = Curves.easeOutCubic.transform(
          ((t - start) / (1 - start)).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 16),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Small uppercase label, e.g. "BEFORE YOUR VISIT".
class SceneEyebrow extends StatelessWidget {
  const SceneEyebrow(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: color ?? context.eco.accent,
      ),
    );
  }
}
