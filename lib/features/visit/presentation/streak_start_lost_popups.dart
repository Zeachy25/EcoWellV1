part of 'streak_popup.dart';

// The "start a streak" and "streak ended" popups and their cold flame.

class StreakStartPopup extends ConsumerWidget {
  const StreakStartPopup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(dashboardProvider);
    final visited = _weekVisited(
      dash.hasValue ? dash.value : null,
      includeToday: false,
    );

    return _PopupShell(
      confetti: true,
      vividConfetti: true,
      children: [
        // No streak yet, so the flame counts 0.
        const _StreakFlameHero(
          number: 0,
          unitLabel: 'Start your streak',
          detail: 'One visit lights the flame',
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _Absorb(
          child: _StreakBottomCard(
            visited: visited,
            title: 'Ready when you are',
            subtitle:
                'Visit a green space today. Come back within 24 hours to keep it going.',
            streakDays: 0,
          ),
        ),
        SizedBox(height: Responsive.size(context, 20)),
        const _PrimaryButton(
          label: 'Let\u2019s go!',
          color: AppColors.streakOrange,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Streak ended popup
// ─────────────────────────────────────────────────────────────────────────────

class StreakLostPopup extends ConsumerWidget {
  const StreakLostPopup({
    super.key,
    this.ended = true,
    this.lostStreak = 0,
    this.longest = 0,
    this.lastVisit,
  });

  final bool ended;
  final int lostStreak;
  final int longest;
  final DateTime? lastVisit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(dashboardProvider);
    final visited = _weekVisited(
      dash.hasValue ? dash.value : null,
      includeToday: false,
    );
    final best = longest > lostStreak ? longest : lostStreak;

    final String title;
    final String body;
    if (ended) {
      title = lostStreak > 0
          ? 'Your $lostStreak-day streak ended'
          : 'Your streak ended';
      body =
          'More than 24 hours passed without a visit. '
          'Every streak starts again with one visit.';
    } else {
      title = 'Start your streak';
      body =
          'Finish a visit to begin. '
          'Visit again within 24 hours to keep it going.';
    }

    return _PopupShell(
      children: [
        _ColdFlameHero(number: ended ? lostStreak : 0),
        SizedBox(height: Responsive.size(context, 18)),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 24),
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        SizedBox(height: Responsive.size(context, 8)),
        Text(
          body,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 14),
            height: 1.4,
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _Absorb(
          child: _ColdCard(
            visited: visited,
            ended: ended,
            best: best,
            lastVisit: lastVisit,
          ),
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _PrimaryButton(
          label: ended ? 'Start a new streak' : 'Got it',
          color: AppColors.primaryGreen,
        ),
        if (ended)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Not now',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.75)),
            ),
          ),
      ],
    );
  }
}

String _lastVisitLabel(DateTime when) {
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final d = when.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final mm = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? 'AM' : 'PM';
  final prefix = diff == 0
      ? 'Today'
      : diff == 1
      ? 'Yesterday'
      : names[d.weekday - 1];
  return '$prefix, $h12:$mm $ap';
}

/// Week so far, plus the two facts that matter after a break: how long the
/// best streak was and when the last visit happened.
class _ColdCard extends StatelessWidget {
  const _ColdCard({
    required this.visited,
    required this.ended,
    required this.best,
    required this.lastVisit,
  });

  final Set<int> visited;
  final bool ended;
  final int best;
  final DateTime? lastVisit;

  @override
  Widget build(BuildContext context) {
    final lv = lastVisit;
    final hasStats = ended && (best > 0 || lv != null);

    return Container(
      width: double.infinity,
      padding: _cardPadding(context),
      decoration: _cardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WeekRow(visited: visited),
          SizedBox(height: Responsive.size(context, 14).clamp(10.0, 14.0)),
          const _CardDivider(),
          SizedBox(height: Responsive.size(context, 14).clamp(10.0, 14.0)),
          if (hasStats)
            Row(
              children: [
                if (best > 0)
                  Expanded(
                    child: _Stat(
                      label: 'Best streak',
                      value: '$best ${best == 1 ? 'day' : 'days'}',
                    ),
                  ),
                if (lv != null)
                  Expanded(
                    child: _Stat(
                      label: 'Last visit',
                      value: _lastVisitLabel(lv),
                    ),
                  ),
              ],
            )
          else
            Text(
              'Every streak starts with one visit.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 13.5),
                fontWeight: FontWeight.w700,
                color: context.eco.textPrimary,
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 12),
            color: context.eco.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 15),
            fontWeight: FontWeight.w800,
            color: context.eco.textPrimary,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Flame that has gone out
// ─────────────────────────────────────────────────────────────────────────────

/// The flame silhouette cools from orange to ash grey as the popup opens, then
/// a few wisps of smoke keep rising. With reduced motion it simply starts out.
class _ColdFlameHero extends StatefulWidget {
  const _ColdFlameHero({required this.number});

  final int number;

  @override
  State<_ColdFlameHero> createState() => _ColdFlameHeroState();
}

class _ColdFlameHeroState extends State<_ColdFlameHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop.value = 0.3;
    } else {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduce ? 1.0 : 0.0, end: 1.0),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 1600),
      curve: Curves.easeOutCubic,
      builder: (context, cool, _) {
        return SizedBox(
          width: 200,
          height: 220,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _ColdFlamePainter(loop: _loop, cool: cool),
                  ),
                ),
              ),
              // Orb center sits at h * 0.78, so alignment y = 2 * 0.78 - 1.
              Positioned.fill(
                child: Align(
                  alignment: const Alignment(0, 0.56),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 70),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        // Counts down to 0 while the flame goes out.
                        '${(widget.number * (1 - cool)).round()}',
                        style: const TextStyle(
                          fontFamily: 'serif',
                          fontSize: 44,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF78909C),
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ColdFlamePainter extends CustomPainter {
  _ColdFlamePainter({required this.loop, required this.cool})
    : super(repaint: loop);

  final Animation<double> loop;

  /// 0 = still burning (orange), 1 = fully out (ash grey).
  final double cool;

  Path _drop(double cx, double top, double bottom, double halfW) {
    final h = bottom - top;
    return Path()
      ..moveTo(cx, top)
      ..cubicTo(
        cx + halfW * 0.10,
        top + h * 0.28,
        cx + halfW * 1.15,
        top + h * 0.42,
        cx + halfW * 0.95,
        top + h * 0.74,
      )
      ..cubicTo(
        cx + halfW * 0.80,
        bottom,
        cx - halfW * 0.80,
        bottom,
        cx - halfW * 0.95,
        top + h * 0.74,
      )
      ..cubicTo(
        cx - halfW * 1.15,
        top + h * 0.42,
        cx - halfW * 0.10,
        top + h * 0.28,
        cx,
        top,
      )
      ..close();
  }

  Paint _gradient(Path path, Color top, Color bottom) {
    return Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, bottom],
      ).createShader(path.getBounds());
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final baseY = h * 0.97;
    final c = cool.clamp(0.0, 1.0);

    // Last of the warm glow, fading as the flame goes out.
    if (c < 1) {
      final center = Offset(cx, h * 0.66);
      final r = w * 0.62;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFF7043).withValues(alpha: 0.38 * (1 - c)),
              const Color(0x00FF9100),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    // Body: orange -> ash grey.
    final outer = _drop(cx, h * 0.34, baseY, w * 0.30);
    canvas.drawPath(
      outer,
      _gradient(
        outer,
        Color.lerp(const Color(0xFFE53012), const Color(0xFF5E7480), c)!,
        Color.lerp(const Color(0xFFFFB300), const Color(0xFF9FB1BA), c)!,
      ),
    );
    final inner = _drop(cx, h * 0.52, baseY - h * 0.02, w * 0.20);
    canvas.drawPath(
      inner,
      _gradient(
        inner,
        Color.lerp(const Color(0xFFFFEE58), const Color(0xFFB4C3CB), c)!,
        Color.lerp(const Color(0xFFFFF9C4), const Color(0xFFD5DFE4), c)!,
      ),
    );

    // Pale orb that holds the number.
    final orbCenter = Offset(cx, h * 0.78);
    final orbR = w * 0.19;
    canvas.drawCircle(
      orbCenter,
      orbR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(const Color(0xFFFFFDE7), const Color(0xFFF1F5F7), c)!,
            Color.lerp(const Color(0xFFFFEE58), const Color(0xFFD9E2E7), c)!,
            const Color(0x00D9E2E7),
          ],
          stops: const [0.0, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: orbCenter, radius: orbR)),
    );

    // Smoke wisps rising from the tip once the flame has gone out.
    final smokeAlpha = c * c;
    if (smokeAlpha > 0.01) {
      final puff = Paint()
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      for (var k = 0; k < 3; k++) {
        final p = (loop.value + k / 3) % 1.0;
        for (var j = 0; j < 14; j++) {
          final q = p - j * 0.022;
          if (q < 0) continue;
          final x =
              cx +
              (k - 1) * w * 0.07 +
              sin(q * pi * 3 + k * 2) * w * (0.04 + 0.10 * q);
          final y = h * 0.34 - q * h * 0.30;
          final alpha = (1 - q) * (1 - j / 14) * 0.30 * smokeAlpha;
          canvas.drawCircle(
            Offset(x, y),
            3 + q * 9,
            puff..color = const Color(0xFFCFD8DC).withValues(alpha: alpha),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ColdFlamePainter oldDelegate) =>
      oldDelegate.cool != cool;
}

// ─────────────────────────────────────────────────────────────────────────────
// Confetti
// ─────────────────────────────────────────────────────────────────────────────
