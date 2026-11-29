part of 'streak_popup.dart';

// Confetti and party poppers shown when a streak grows.

/// One burst of confetti that falls once when the popup opens, then is gone.
/// It stays in the app's own colors (flame orange, amber, leaf greens) and is
/// skipped entirely when the device asks for reduced motion.
class _ConfettiBurst extends StatefulWidget {
  const _ConfettiBurst({this.vivid = false});

  final bool vivid;

  @override
  State<_ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<_ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..forward();

  late final List<_Piece> _pieces = _makePieces(widget.vivid);

  static List<_Piece> _makePieces(bool vivid) {
    final r = Random(7);
    const brand = [
      Color(0xFFFF8F3A),
      Color(0xFFFFC857),
      Color(0xFF8CE0C7),
      Color(0xFF2E9E6B),
      Color(0xFFFFF4E0),
    ];
    const party = [
      Color(0xFFFF6FA5),
      Color(0xFF4FC3F7),
      Color(0xFFB388FF),
      Color(0xFFB6E35A),
    ];
    final colors = vivid ? [...brand, ...party] : brand;
    return List.generate(vivid ? 72 : 48, (i) {
      return _Piece(
        x: r.nextDouble(),
        delay: r.nextDouble() * 0.35,
        speed: 0.78 + r.nextDouble() * 0.3,
        swayAmp: 8 + r.nextDouble() * 18,
        swayFreq: 1 + r.nextDouble() * 1.6,
        phase: r.nextDouble() * 2 * pi,
        rot: r.nextDouble() * 2 * pi,
        rotSpeed: (r.nextDouble() * 2 - 1) * 7,
        w: 6 + r.nextDouble() * 5,
        h: 10 + r.nextDouble() * 9,
        color: colors[r.nextInt(colors.length)],
      );
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return SizedBox.expand(
      child: CustomPaint(painter: _ConfettiPainter(_c, _pieces)),
    );
  }
}

class _Piece {
  const _Piece({
    required this.x,
    required this.delay,
    required this.speed,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.rot,
    required this.rotSpeed,
    required this.w,
    required this.h,
    required this.color,
  });

  final double x; // 0..1 across the screen
  final double delay; // 0..0.35 of the burst
  final double speed; // fall distance factor
  final double swayAmp;
  final double swayFreq;
  final double phase;
  final double rot;
  final double rotSpeed;
  final double w;
  final double h;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.anim, this.pieces) : super(repaint: anim);

  final Animation<double> anim;
  final List<_Piece> pieces;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    for (final p in pieces) {
      final lt = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (lt <= 0) continue;
      final y = -24 + lt * (size.height + 48) * p.speed;
      final x =
          p.x * size.width +
          sin(lt * p.swayFreq * 2 * pi + p.phase) * p.swayAmp;
      final alpha = lt < 0.75 ? 1.0 : ((1 - lt) / 0.25).clamp(0.0, 1.0);
      // Pieces flutter: they look thin as they turn edge-on.
      final flip = cos(lt * 9 + p.phase).abs().clamp(0.15, 1.0);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.rot + lt * p.rotSpeed);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p.w, height: p.h * flip),
          const Radius.circular(2),
        ),
        Paint()..color = p.color.withValues(alpha: alpha),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// Party poppers
// ─────────────────────────────────────────────────────────────────────────────

/// A party popper on each side of the screen. Each tube pops in from the edge,
/// fires twice (a big burst, then a smaller one) and slides away. The confetti
/// has real throw physics: it shoots up and across the screen, slows in the
/// air, then flutters down. It uses the same bright pieces as the falling
/// confetti. Skipped entirely when the device asks for reduced motion.
class _PartyPoppers extends StatefulWidget {
  const _PartyPoppers();

  @override
  State<_PartyPoppers> createState() => _PartyPoppersState();
}

class _PartyPoppersState extends State<_PartyPoppers>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_PopperPainter.total * 1000).round()),
  )..forward();

  late final List<_Shot> _shots = _makeShots();

  static List<_Shot> _makeShots() {
    final r = Random(21);
    const colors = [
      Color(0xFFFF8F3A),
      Color(0xFFFFC857),
      Color(0xFF8CE0C7),
      Color(0xFF2E9E6B),
      Color(0xFFFFF4E0),
      Color(0xFFFF6FA5),
      Color(0xFF4FC3F7),
      Color(0xFFB388FF),
      Color(0xFFB6E35A),
    ];
    final shots = <_Shot>[];
    for (final left in [true, false]) {
      for (var wave = 0; wave < 2; wave++) {
        final count = wave == 0 ? 36 : 24;
        for (var i = 0; i < count; i++) {
          final roll = r.nextDouble();
          shots.add(
            _Shot(
              left: left,
              wave: wave,
              angleJitter: (r.nextDouble() * 2 - 1) * 0.5,
              speed: (wave == 0 ? 1150 : 950) + r.nextDouble() * 850,
              delay: r.nextDouble() * 0.06,
              kind: roll < 0.55 ? 0 : (roll < 0.75 ? 1 : 2),
              w: 6 + r.nextDouble() * 5,
              h: 10 + r.nextDouble() * 9,
              rot: r.nextDouble() * 2 * pi,
              rotSpeed: (r.nextDouble() * 2 - 1) * 9,
              phase: r.nextDouble() * 2 * pi,
              sway: 6 + r.nextDouble() * 14,
              swayFreq: 4 + r.nextDouble() * 4,
              color: colors[r.nextInt(colors.length)],
            ),
          );
        }
      }
    }
    return shots;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return SizedBox.expand(
      child: RepaintBoundary(
        child: CustomPaint(painter: _PopperPainter(_c, _shots)),
      ),
    );
  }
}

class _Shot {
  const _Shot({
    required this.left,
    required this.wave,
    required this.angleJitter,
    required this.speed,
    required this.delay,
    required this.kind,
    required this.w,
    required this.h,
    required this.rot,
    required this.rotSpeed,
    required this.phase,
    required this.sway,
    required this.swayFreq,
    required this.color,
  });

  final bool left;
  final int wave; // which firing it belongs to
  final double angleJitter; // spread around the tube's aim
  final double speed; // launch speed, px/s
  final double delay; // tiny stagger so it does not leave in one clump
  final int kind; // 0 = strip, 1 = dot, 2 = streamer
  final double w;
  final double h;
  final double rot;
  final double rotSpeed;
  final double phase;
  final double sway;
  final double swayFreq;
  final Color color;
}

class _PopperPainter extends CustomPainter {
  _PopperPainter(this.anim, this.shots) : super(repaint: anim);

  final Animation<double> anim;
  final List<_Shot> shots;

  /// Whole sequence, in seconds.
  static const double total = 4.0;

  /// Tubes slide in, fire, then slide out.
  static const double _enterEnd = 0.55;
  static const List<double> _fires = [0.55, 1.35];
  static const double _exitStart = 3.15;

  /// Pieces live this long after leaving the tube.
  static const double _life = 2.6;

  // Throw physics: gravity and air drag. High drag makes pieces burst out fast
  // and then slow down and flutter, like real confetti.
  static const double _g = 520;
  static const double _k = 3.0;

  // The tube points up and toward the middle of the screen.
  static const double _leftAim = -1.0807; // about -62 degrees
  static const double _rightAim = -2.0609; // mirrored

  Offset _mouth(Size size, bool left) =>
      Offset(left ? 46 : size.width - 46, size.height * 0.74);

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * total;

    for (final left in [true, false]) {
      _cannon(canvas, size, left, t);
    }
    for (final left in [true, false]) {
      for (final f in _fires) {
        _flash(canvas, size, left, t - f);
      }
    }
    for (final sh in shots) {
      _piece(canvas, size, sh, t);
    }
  }

  void _cannon(Canvas canvas, Size size, bool left, double t) {
    final m = _mouth(size, left);
    final aim = left ? _leftAim : _rightAim;
    final dir = Offset(cos(aim), sin(aim));

    final enter = Curves.easeOutBack.transform((t / _enterEnd).clamp(0.0, 1.0));
    final exit = Curves.easeInCubic.transform(
      ((t - _exitStart) / 0.7).clamp(0.0, 1.0),
    );
    final pull = (1 - enter) * 170 + exit * 170;

    // A small recoil kick each time it fires.
    var kick = 0.0;
    for (final f in _fires) {
      final k = (t - f) / 0.28;
      if (k > 0 && k < 1) kick = max(kick, sin(k * pi));
    }

    final pos = m - dir * (pull + 10 * kick);
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(aim + pi / 2); // local "up" points along the aim
    canvas.scale(1 + 0.10 * kick);

    final cone = Path()
      ..moveTo(-24, 0)
      ..lineTo(24, 0)
      ..lineTo(7, 86)
      ..lineTo(-7, 86)
      ..close();
    final body = Rect.fromLTWH(-24, 0, 48, 86);

    canvas.drawPath(
      cone,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      cone,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFF6D00), Color(0xFFFFA24C), Color(0xFFFF6D00)],
        ).createShader(body),
    );

    canvas.save();
    canvas.clipPath(cone);
    final stripe = Paint()..color = const Color(0xFFFFF4E0);
    for (var i = 0; i < 3; i++) {
      final y = 16.0 + i * 24;
      canvas.drawPath(
        Path()
          ..moveTo(-30, y)
          ..lineTo(30, y - 10)
          ..lineTo(30, y - 1)
          ..lineTo(-30, y + 9)
          ..close(),
        stripe,
      );
    }
    canvas.restore();

    // The open end, with a dark inside.
    final mouth = Rect.fromCenter(center: Offset.zero, width: 50, height: 15);
    canvas.drawOval(mouth, Paint()..color = const Color(0xFF143D2B));
    canvas.drawOval(
      mouth,
      Paint()
        ..color = const Color(0xFFFFC857)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.restore();
  }

  /// The pop itself: a ring and short rays at the mouth.
  void _flash(Canvas canvas, Size size, bool left, double since) {
    if (since < 0 || since > 0.4) return;
    final p = since / 0.4;
    final aim = left ? _leftAim : _rightAim;
    final c = _mouth(size, left) + Offset(cos(aim), sin(aim)) * 8;

    canvas.drawCircle(
      c,
      12 + 60 * p,
      Paint()
        ..color = Colors.white.withValues(alpha: (1 - p) * 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + 4 * (1 - p),
    );
    final ray = Paint()
      ..color = const Color(0xFFFFC857).withValues(alpha: 1 - p)
      ..strokeWidth = 1 + 3 * (1 - p)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * 2 * pi + 0.2;
      final d = Offset(cos(a), sin(a));
      canvas.drawLine(
        c + d * (10 + 22 * p),
        c + d * (16 + 22 * p + 60 * p),
        ray,
      );
    }
  }

  void _piece(Canvas canvas, Size size, _Shot s, double t) {
    final lt = t - _fires[s.wave] - s.delay;
    if (lt <= 0 || lt > _life) return;

    final aim = (s.left ? _leftAim : _rightAim) + s.angleJitter;
    final vx = cos(aim) * s.speed;
    final vy = sin(aim) * s.speed;
    final e = 1 - exp(-_k * lt);
    final m = _mouth(size, s.left);
    final x = m.dx + vx * e / _k + sin(lt * s.swayFreq + s.phase) * s.sway * e;
    final y = m.dy + (_g / _k) * lt + (vy - _g / _k) * e / _k;

    final alpha = lt < _life * 0.75
        ? 1.0
        : ((1 - lt / _life) / 0.25).clamp(0.0, 1.0);
    final paint = Paint()..color = s.color.withValues(alpha: alpha);

    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(s.rot + lt * s.rotSpeed);
    switch (s.kind) {
      case 0:
        // Strips flutter: they look thin as they turn edge-on.
        final flip = cos(lt * 10 + s.phase).abs().clamp(0.2, 1.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: s.w,
              height: s.h * flip,
            ),
            const Radius.circular(2),
          ),
          paint,
        );
      case 1:
        canvas.drawCircle(Offset.zero, s.w * 0.45, paint);
      default:
        // A curly streamer.
        final path = Path()..moveTo(0, -13);
        for (var i = 1; i <= 6; i++) {
          path.lineTo(sin(i * 1.3 + s.phase + lt * 8) * 5, -13 + i * 4.4);
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = s.color.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PopperPainter oldDelegate) => false;
}
