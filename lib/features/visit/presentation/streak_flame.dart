part of 'streak_popup.dart';

// The animated flame at the top of the streak popup.

/// Center hero: a living flame (swaying tongues, flicker, pulsing glow,
/// rising embers) with the streak number in its glowing core, and the unit
/// label underneath.
class _StreakFlameHero extends StatefulWidget {
  const _StreakFlameHero({
    required this.number,
    this.countFrom,
    required this.unitLabel,
    this.detail,
  });

  final int number;

  /// If set, the number counts up from here to [number] when the popup opens.
  final int? countFrom;
  final String unitLabel;
  final String? detail;

  @override
  State<_StreakFlameHero> createState() => _StreakFlameHeroState();
}

class _StreakFlameHeroState extends State<_StreakFlameHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Ember> _embers;

  @override
  void initState() {
    super.initState();
    // One seamless loop. All motion inside the painter uses whole-number
    // multiples of this cycle, so it never jumps when it restarts.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    final rnd = Random(11);
    const count = 14;
    _embers = List.generate(count, (i) {
      return _Ember(
        offset: (i / count + rnd.nextDouble() * 0.05) % 1.0,
        cycles: rnd.nextBool() ? 1.0 : 2.0,
        xBias: rnd.nextDouble() * 2 - 1,
        size: 1.6 + rnd.nextDouble() * 1.8,
        drift: 0.5 + rnd.nextDouble(),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Ignite: the flame grows up from its base when the popup opens.
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.3, end: 1.0),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutBack,
          builder: (context, scale, child) {
            return Transform.scale(
              scale: scale,
              alignment: Alignment.bottomCenter,
              child: child,
            );
          },
          child: SizedBox(
            width: 200,
            height: 220,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _LiveFlamePainter(
                        animation: _controller,
                        embers: _embers,
                      ),
                    ),
                  ),
                ),
                // Streak number sitting in the glowing orb at the flame's
                // base, pulsing with it. Alignment y = 2 * orbY - 1, so it
                // matches the orb center at h * 0.75 in the painter.
                Positioned.fill(
                  child: Align(
                    alignment: const Alignment(0, 0.60),
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final pulse =
                            1 + 0.035 * sin(_controller.value * 2 * pi * 2);
                        return Transform.scale(scale: pulse, child: child);
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 76),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: TweenAnimationBuilder<int>(
                            tween: IntTween(
                              begin: widget.countFrom ?? widget.number,
                              end: widget.number,
                            ),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 1100),
                            curve: Curves.easeOutCubic,
                            builder: (context, v, _) => Text(
                              '$v',
                              style: const TextStyle(
                                fontFamily: 'serif',
                                fontSize: 50,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFD32F2F),
                                letterSpacing: -1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.unitLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
            color: Colors.white,
            shadows: [Shadow(color: Color(0x66FF6D00), blurRadius: 18)],
          ),
        ),
        if (widget.detail != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              widget.detail!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Flame painter (unchanged)
// ─────────────────────────────────────────────────────────────────────────────

class _Ember {
  const _Ember({
    required this.offset,
    required this.cycles,
    required this.xBias,
    required this.size,
    required this.drift,
  });

  final double offset; // start phase 0..1
  final double cycles; // whole number of rises per loop (seamless)
  final double xBias; // -1..1 horizontal spread
  final double size; // base radius
  final double drift; // sideways wobble amount
}

/// Draws a realistic flame every frame from layered, wobbling teardrop shapes:
/// glow -> side tongues -> outer flame -> mid flame -> white-hot core -> orb
/// -> rising embers.
class _LiveFlamePainter extends CustomPainter {
  _LiveFlamePainter({required this.animation, required this.embers})
    : super(repaint: animation);

  final Animation<double> animation;
  final List<_Ember> embers;

  /// Builds one flame tongue. Base is fixed; the further up, the more it
  /// sways, wobbles at the edges, and flicks at the tip.
  Path _flame({
    required double cx,
    required double baseY,
    required double height,
    required double maxHalfW,
    required double phase,
    required double sway,
    double lean = 0,
  }) {
    final a = animation.value * 2 * pi;
    final h =
        height *
        (1 + 0.045 * sin(a * 2 + phase) + 0.025 * sin(a * 5 + phase * 2));

    const n = 36;
    final left = <Offset>[];
    final right = <Offset>[];

    for (var i = 0; i <= n; i++) {
      final t = i / n; // 0 = base, 1 = tip
      final y = baseY - h * t;

      // Teardrop profile: round belly low down, narrowing to a point.
      final profile = sin(pi * pow(t, 0.55));
      final wobble =
          1 +
          0.07 * sin(a * 3 + t * 8 + phase) +
          0.04 * sin(a * 5 - t * 13 + phase * 2);
      final hw = maxHalfW * profile * wobble;

      final drift =
          sway *
              t *
              t *
              (0.7 * sin(a * 2 + phase) +
                  0.3 * sin(a * 3 + t * 3 + phase * 1.7)) +
          lean * t * t;
      final x = cx + drift;

      left.add(Offset(x - hw, y));
      right.add(Offset(x + hw, y));
    }

    final pts = [...left, ...right.reversed];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset(
        (pts[i].dx + pts[i + 1].dx) / 2,
        (pts[i].dy + pts[i + 1].dy) / 2,
      );
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    path.close();
    return path;
  }

  void _fill(Canvas canvas, Path path, List<Color> colors, {double blur = 0}) {
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(path.getBounds());
    if (blur > 0) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final a = animation.value * 2 * pi;
    final cx = w / 2;
    final baseY = h * 0.97;

    // 1. Pulsing ambient glow
    final glowCenter = Offset(cx, h * 0.58);
    final glowR = w * 0.70 * (1 + 0.05 * sin(a * 2));
    canvas.drawCircle(
      glowCenter,
      glowR,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x55FF7043), Color(0x22FF9100), Color(0x00FF9100)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: glowR)),
    );

    // 2. Side tongues (leaning out, moving out of sync with the main flame)
    _fill(
      canvas,
      _flame(
        cx: cx - w * 0.17,
        baseY: baseY - h * 0.03,
        height: h * 0.66,
        maxHalfW: w * 0.13,
        phase: 1.3,
        sway: w * 0.07,
        lean: -w * 0.09,
      ),
      const [Color(0xFFFF3D00), Color(0xFFFF6D00), Color(0xFFFF9100)],
      blur: 1.2,
    );
    _fill(
      canvas,
      _flame(
        cx: cx + w * 0.17,
        baseY: baseY - h * 0.03,
        height: h * 0.60,
        maxHalfW: w * 0.12,
        phase: 4.2,
        sway: w * 0.07,
        lean: w * 0.09,
      ),
      const [Color(0xFFFF3D00), Color(0xFFFF6D00), Color(0xFFFF9100)],
      blur: 1.2,
    );

    // 3. Outer flame (red-orange tip -> amber base)
    _fill(
      canvas,
      _flame(
        cx: cx,
        baseY: baseY,
        height: h * 0.93,
        maxHalfW: w * 0.37,
        phase: 0,
        sway: w * 0.08,
      ),
      const [
        Color(0xFFE53012),
        Color(0xFFFF3D00),
        Color(0xFFFF6D00),
        Color(0xFFFF9100),
        Color(0xFFFFB300),
      ],
      blur: 0.8,
    );

    // 4. Mid flame (orange -> yellow)
    _fill(
      canvas,
      _flame(
        cx: cx,
        baseY: baseY - h * 0.01,
        height: h * 0.74,
        maxHalfW: w * 0.27,
        phase: 2.1,
        sway: w * 0.06,
      ),
      const [
        Color(0xFFFF9100),
        Color(0xFFFFB300),
        Color(0xFFFFD54F),
        Color(0xFFFFEE58),
      ],
      blur: 1.5,
    );

    // 5. White-hot inner core
    _fill(
      canvas,
      _flame(
        cx: cx,
        baseY: baseY - h * 0.02,
        height: h * 0.52,
        maxHalfW: w * 0.17,
        phase: 3.7,
        sway: w * 0.04,
      ),
      const [Color(0xFFFFF176), Color(0xFFFFF9C4), Color(0xFFFFFFFF)],
      blur: 2.0,
    );

    // 6. Glowing orb that holds the streak number, sitting low in the flame's
    // belly (breathes with the flame)
    final orbCenter = Offset(cx, h * 0.75);
    final orbR = w * 0.20 * (1 + 0.035 * sin(a * 2));
    canvas.drawCircle(
      orbCenter,
      orbR,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFFFFDE7),
            Color(0xFFFFEE58),
            Color(0xFFFFD54F),
            Color(0x00FFB300),
          ],
          stops: [0.0, 0.35, 0.68, 0.88, 1.0],
        ).createShader(Rect.fromCircle(center: orbCenter, radius: orbR)),
    );

    // 7. Embers rising off the flame
    for (final e in embers) {
      final p = (animation.value * e.cycles + e.offset) % 1.0;
      final x =
          cx +
          e.xBias * w * 0.30 +
          sin(p * pi * 3 + e.offset * 2 * pi) * w * 0.05 * e.drift;
      final y = baseY - h * 0.25 - p * h * 0.85;
      final fadeIn = p < 0.1 ? p / 0.1 : 1.0;
      final alpha = ((1 - p) * fadeIn).clamp(0.0, 1.0);
      final radius = e.size * (1 - 0.65 * p);
      final color = Color.lerp(
        const Color(0xFFFFE082),
        const Color(0xFFFF6D00),
        p,
      )!;

      canvas.drawCircle(
        Offset(x, y),
        radius * 2.4,
        Paint()
          ..color = color.withValues(alpha: alpha * 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(
        Offset(x, y),
        radius,
        Paint()..color = color.withValues(alpha: alpha * 0.95),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiveFlamePainter oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Day indicator
// ─────────────────────────────────────────────────────────────────────────────
