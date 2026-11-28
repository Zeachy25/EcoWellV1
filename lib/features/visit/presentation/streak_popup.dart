import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../dashboard/domain/dashboard_models.dart';

/// Encouraging lines shown under the streak count. One is picked at random
/// each time the dialog opens if a generic message is needed.
const _messages = [
  'Nice work! Let\u2019s make it count tomorrow.',
  'You\u2019re building a great habit.',
  'One more day stronger.',
  'Nature is doing its thing.',
  'Consistency looks good on you.',
  'Keep the fire alive.',
  'Your streak is glowing.',
  'See you tomorrow?',
];

/// Shows the celebration dialog when the daily streak increased after a
/// finished visit. Call this after the result screen is already visible.
///
/// It can also be opened from Home for a streak that is still alive. In that
/// case pass [visitedToday] = false (today is not ticked, there is no confetti
/// and the title changes) and an optional [timeLeft] such as "5 h 20 min" for
/// the countdown line.
Future<void> showStreakPopup(
  BuildContext context,
  int streakCount, {
  bool visitedToday = true,
  String? timeLeft,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Daily Streak',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) => StreakPopup(
      streakCount: streakCount,
      visitedToday: visitedToday,
      timeLeft: timeLeft,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
      );
      return ScaleTransition(
        scale: curved,
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}

/// Shows the "start your streak" popup for a user with no streak yet. It uses
/// the bright celebration look (live flame, colorful confetti) because
/// starting something new is good news, unlike the calm "streak ended" popup.
Future<void> showStreakStartPopup(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Start your streak',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) =>
        const StreakStartPopup(),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
      );
      return ScaleTransition(
        scale: curved,
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}

/// Shows the "streak ended" popup. It matches the celebration popup in layout
/// but is calmer: no confetti, no bounce, and the flame goes out as it opens.
///
///  * [ended] true  -> a streak was lost. [lostStreak] is how long it was
///    (0 if unknown), [longest] is the user's best, [lastVisit] the last visit.
///  * [ended] false -> the user has never had a streak; it invites them to
///    start one.
Future<void> showStreakLostPopup(
  BuildContext context, {
  bool ended = true,
  int lostStreak = 0,
  int longest = 0,
  DateTime? lastVisit,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Streak ended',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (context, animation, secondaryAnimation) => StreakLostPopup(
      ended: ended,
      lostStreak: lostStreak,
      longest: longest,
      lastVisit: lastVisit,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.04),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Mon (1) through Sun (7) of the current calendar week that have a visit.
Set<int> _weekVisited(DashboardData? dash, {required bool includeToday}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monday = today.subtract(Duration(days: now.weekday - 1));
  final visited = <int>{if (includeToday) now.weekday};
  if (dash == null) return visited;
  for (final v in dash.recent) {
    final d = v.entryTime.toLocal();
    final day = DateTime(d.year, d.month, d.day);
    final diff = day.difference(monday).inDays;
    if (diff >= 0 && diff < 7) visited.add(diff + 1);
  }
  return visited;
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared frame
// ─────────────────────────────────────────────────────────────────────────────

/// Night-time frame for both popups: blurred app behind a deep green scrim
/// (so the flame is the brightest thing on screen), close button, and a
/// centered column. Tapping outside the content closes the popup.
class _PopupShell extends StatelessWidget {
  const _PopupShell({
    required this.children,
    this.confetti = false,
    this.vividConfetti = false,
  });

  final List<Widget> children;
  final bool confetti;

  /// More colors and more pieces, for the "start your streak" popup.
  final bool vividConfetti;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -0.35),
                    radius: 1.1,
                    colors: [Color(0xCC1B4D36), Color(0xF2092017)],
                  ),
                ),
              ),
            ),
            if (confetti)
              IgnorePointer(child: _ConfettiBurst(vivid: vividConfetti)),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: Responsive.horizontalPadding(context),
                    vertical: Responsive.size(context, 12),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.28),
                                ),
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: Responsive.size(context, 4)),
                        ...children,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Party poppers sit in front, so their confetti flies across the
            // card instead of hiding behind it.
            if (confetti) const IgnorePointer(child: _PartyPoppers()),
          ],
        ),
      ),
    );
  }
}

/// Taps inside the card shouldn't dismiss the popup.
class _Absorb extends StatelessWidget {
  const _Absorb({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: child,
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: Responsive.size(context, 50).clamp(44.0, 54.0),
      child: ElevatedButton(
        onPressed: () => Navigator.of(context).pop(),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 4,
          shadowColor: color.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              Responsive.radius(context, 16),
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 15),
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Celebration popup (streak is alive)
// ─────────────────────────────────────────────────────────────────────────────

class StreakPopup extends ConsumerStatefulWidget {
  const StreakPopup({
    super.key,
    required this.streakCount,
    this.visitedToday = true,
    this.timeLeft,
  });

  /// Total consecutive days, straight from the visit result.
  final int streakCount;

  /// False when opened from Home before today's visit.
  final bool visitedToday;

  /// Time left to keep the streak, e.g. "5 h 20 min". Optional.
  final String? timeLeft;

  @override
  ConsumerState<StreakPopup> createState() => _StreakPopupState();
}

class _StreakPopupState extends ConsumerState<StreakPopup> {
  late final String _message = _messages[Random().nextInt(_messages.length)];

  /// Days below a week stay in days; a full week or more is shown as weeks.
  bool get _inWeeks => widget.streakCount >= 7;

  /// The big number matches the unit: weeks once there is a full week.
  int get _number => _inWeeks ? widget.streakCount ~/ 7 : widget.streakCount;

  String get _unitLabel => _inWeeks ? 'week streak' : 'day streak';

  String? get _detail =>
      _inWeeks ? '${widget.streakCount} days in a row' : null;

  String get _subtitleText {
    if (!widget.visitedToday) {
      return widget.timeLeft == null
          ? 'Visit a green space today to keep it going'
          : 'Visit a green space within ${widget.timeLeft} to keep it going';
    }
    if (_inWeeks) return _message;
    return 'Let\u2019s make it Day ${widget.streakCount + 1} tomorrow';
  }

  @override
  Widget build(BuildContext context) {
    final dash = ref.watch(dashboardProvider);
    final visited = _weekVisited(
      dash.hasValue ? dash.value : null,
      includeToday: widget.visitedToday,
    );

    return _PopupShell(
      confetti: widget.visitedToday,
      children: [
        _StreakFlameHero(
          number: _number,
          // Just finished a visit: the number rolls up from the day before.
          countFrom:
              (widget.visitedToday && !_inWeeks && _number >= 1) ? _number - 1 : null,
          unitLabel: _unitLabel,
          detail: _detail,
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _Absorb(
          child: _StreakBottomCard(
            visited: visited,
            title: widget.visitedToday ? 'Nice work!' : 'Keep it going',
            subtitle: _subtitleText,
            streakDays: widget.streakCount,
          ),
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _PrimaryButton(
          label: widget.visitedToday ? 'Awesome, keep going!' : 'Got it',
          color: AppColors.streakOrange,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Animated flame hero
// ─────────────────────────────────────────────────────────────────────────────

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
  _LiveFlamePainter({
    required this.animation,
    required this.embers,
  }) : super(repaint: animation);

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
    final h = height *
        (1 + 0.045 * sin(a * 2 + phase) + 0.025 * sin(a * 5 + phase * 2));

    const n = 36;
    final left = <Offset>[];
    final right = <Offset>[];

    for (var i = 0; i <= n; i++) {
      final t = i / n; // 0 = base, 1 = tip
      final y = baseY - h * t;

      // Teardrop profile: round belly low down, narrowing to a point.
      final profile = sin(pi * pow(t, 0.55));
      final wobble = 1 +
          0.07 * sin(a * 3 + t * 8 + phase) +
          0.04 * sin(a * 5 - t * 13 + phase * 2);
      final hw = maxHalfW * profile * wobble;

      final drift = sway *
              t *
              t *
              (0.7 * sin(a * 2 + phase) + 0.3 * sin(a * 3 + t * 3 + phase * 1.7)) +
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

  void _fill(
    Canvas canvas,
    Path path,
    List<Color> colors, {
    double blur = 0,
  }) {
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
          colors: [
            Color(0x55FF7043),
            Color(0x22FF9100),
            Color(0x00FF9100),
          ],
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
      final x = cx +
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

/// Circular day indicator for Monday through Sunday.
class _DayIndicator extends StatelessWidget {
  const _DayIndicator({
    required this.label,
    required this.isVisited,
    required this.isToday,
  });

  final String label;
  final bool isVisited;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final double circleSize = Responsive.size(context, 32).clamp(24.0, 36.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: circleSize,
          height: circleSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isVisited
                ? const Color(0xFF2E9E6B)
                : (isToday
                    ? const Color(0xFFE8F5EE)
                    : const Color(0xFFF5FAF7)),
            border: Border.all(
              color: isVisited
                  ? const Color(0xFF237E55)
                  : (isToday
                      ? const Color(0xFF38B289)
                      : const Color(0xFF90D5B7)),
              width: isToday ? 2.0 : 1.4,
            ),
            boxShadow: isVisited
                ? [
                    BoxShadow(
                      color: const Color(0xFF2E9E6B).withValues(alpha: 0.35),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: isVisited
                ? Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: Responsive.size(context, 18).clamp(14.0, 20.0),
                  )
                : (isToday
                    ? Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF38B289),
                        ),
                      )
                    : null),
          ),
        ),
        SizedBox(height: Responsive.size(context, 6).clamp(3.0, 6.0)),
        Text(
          label,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 12),
            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
            color: isToday ? AppColors.textPrimary : const Color(0xFF55695C),
          ),
        ),
      ],
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// Cards
// ─────────────────────────────────────────────────────────────────────────────

const _milestones = [3, 7, 14, 30, 60, 100];

String _milestoneLabel(int days) {
  if (days == 7) return '1 week';
  if (days == 14) return '2 weeks';
  return '$days days';
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(
    Responsive.radius(context, 24).clamp(16.0, 24.0),
  ),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.28),
      blurRadius: Responsive.size(context, 24).clamp(12.0, 24.0),
      offset: Offset(0, Responsive.size(context, 10).clamp(5.0, 10.0)),
    ),
  ],
);

EdgeInsets _cardPadding(BuildContext context) => EdgeInsets.symmetric(
  horizontal: Responsive.size(context, 12).clamp(10.0, 16.0),
  vertical: Responsive.size(context, 16).clamp(12.0, 18.0),
);

/// Mon-Sun row shared by both cards.
class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.visited});

  final Set<int> visited;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final todayWeekday = DateTime.now().weekday;
    return Row(
      children: [
        for (var i = 1; i <= 7; i++)
          Expanded(
            child: _DayIndicator(
              label: _days[i - 1],
              isVisited: visited.contains(i),
              isToday: i == todayWeekday,
            ),
          ),
      ],
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 1,
      color: const Color(0xFFE2EBE5),
    );
  }
}

/// Week tracker, message, and a progress bar to the next milestone.
class _StreakBottomCard extends StatelessWidget {
  const _StreakBottomCard({
    required this.visited,
    required this.title,
    required this.subtitle,
    required this.streakDays,
  });

  final Set<int> visited;
  final String title;
  final String subtitle;
  final int streakDays;

  @override
  Widget build(BuildContext context) {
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
          SizedBox(height: Responsive.size(context, 14).clamp(8.0, 14.0)),
          Text(
            title,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 17),
              fontWeight: FontWeight.w800,
              color: AppColors.streakOrange,
              letterSpacing: 0.2,
            ),
          ),
          SizedBox(height: Responsive.size(context, 4)),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 13),
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF3B5045),
            ),
          ),
          _MilestoneBar(days: streakDays),
        ],
      ),
    );
  }
}

/// "Next: 1 week . 3 days to go" with a bar that fills when the popup opens.
class _MilestoneBar extends StatelessWidget {
  const _MilestoneBar({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final next = _milestones.where((m) => m > days).firstOrNull;
    if (next == null) return const SizedBox.shrink();
    final prev = _milestones.where((m) => m <= days).fold<int>(
      0,
      (a, b) => b > a ? b : a,
    );
    final progress = ((days - prev) / (next - prev)).clamp(0.0, 1.0);
    final toGo = next - days;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Padding(
      padding: EdgeInsets.only(top: Responsive.size(context, 16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Next: ${_milestoneLabel(next)}',
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 12.5),
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                '$toGo ${toGo == 1 ? 'day' : 'days'} to go',
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 12),
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration:
                reduce ? Duration.zero : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 8,
                backgroundColor: AppColors.streakOrange.withValues(alpha: 0.16),
                valueColor: const AlwaysStoppedAnimation(
                  AppColors.streakOrange,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// Start your streak popup (no streak yet)
// ─────────────────────────────────────────────────────────────────────────────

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
      title =
          lostStreak > 0 ? 'Your $lostStreak-day streak ended' : 'Your streak ended';
      body = 'More than 24 hours passed without a visit. '
          'Every streak starts again with one visit.';
    } else {
      title = 'Start your streak';
      body = 'Finish a visit to begin. '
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
                    child: _Stat(label: 'Last visit', value: _lastVisitLabel(lv)),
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
                color: AppColors.textPrimary,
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
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 15),
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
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
      final puff = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      for (var k = 0; k < 3; k++) {
        final p = (loop.value + k / 3) % 1.0;
        for (var j = 0; j < 14; j++) {
          final q = p - j * 0.022;
          if (q < 0) continue;
          final x = cx +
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
      final x = p.x * size.width +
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
    final exit =
        Curves.easeInCubic.transform(((t - _exitStart) / 0.7).clamp(0.0, 1.0));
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
      canvas.drawLine(c + d * (10 + 22 * p), c + d * (16 + 22 * p + 60 * p), ray);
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

    final alpha =
        lt < _life * 0.75 ? 1.0 : ((1 - lt / _life) / 0.25).clamp(0.0, 1.0);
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
            Rect.fromCenter(center: Offset.zero, width: s.w, height: s.h * flip),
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