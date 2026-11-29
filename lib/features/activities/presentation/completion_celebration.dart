import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/activity_models.dart';

/// The "Well done" screen: confetti burst, a pop-up summary card in a modern
/// card style, quick stats, and an optional "how do you feel" check-in.
class CelebrationView extends StatefulWidget {
  const CelebrationView({
    super.key,
    required this.activity,
    required this.onDone,
    required this.onRepeat,
  });

  final Activity activity;
  final VoidCallback onDone;
  final VoidCallback onRepeat;

  @override
  State<CelebrationView> createState() => _CelebrationViewState();
}

class _CelebrationViewState extends State<CelebrationView>
    with TickerProviderStateMixin {
  late final AnimationController _confetti = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  final List<_Piece> _pieces = () {
    final r = math.Random(7);
    return List.generate(90, (_) => _Piece(r));
  }();

  bool _started = false;
  int? _mood;

  static const _moods = ['😣', '😕', '😐', '🙂', '😌'];
  static const _moodLabels = [
    'Very tense',
    'A bit tense',
    'Neutral',
    'Good',
    'Calm',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    HapticFeedback.mediumImpact();
    if (MediaQuery.of(context).disableAnimations) {
      _pop.value = 1; // respect "reduce motion": no confetti, no bounce
      return;
    }
    _pop.forward();
    _confetti.forward();
    _pulse.repeat();
  }

  @override
  void dispose() {
    _confetti.dispose();
    _pop.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final a = widget.activity;
    final rounds = a.steps
        .where((s) => s.isBreathing)
        .fold<int>(0, (n, s) => n + s.rounds);
    final palette = <Color>[
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      const Color(0xFFFFC857),
      const Color(0xFFFF8FA3),
      const Color(0xFF7BDFF2),
    ];

    final card = Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .14),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, _) => Transform.scale(
                    scale: 1 + .35 * _pulse.value,
                    child: Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.primary.withValues(
                            alpha: .4 * (1 - _pulse.value),
                          ),
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [scheme.primary, scheme.tertiary],
                    ),
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 52,
                    color: scheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Well done',
            style: text.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'You finished ${a.title}.\nTake a moment to notice how you feel.',
            textAlign: TextAlign.center,
            style: text.bodyMedium,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.timer_outlined,
                  value: a.durationText,
                  label: 'Time',
                ),
              ),
              if (rounds > 0) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _Stat(
                    icon: Icons.loop,
                    value: '$rounds',
                    label: 'Rounds',
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(
                  icon: Icons.checklist_rounded,
                  value: '${a.steps.length}',
                  label: 'Steps',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text('How do you feel now?', style: text.labelLarge),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < _moods.length; i++)
                Semantics(
                  button: true,
                  selected: _mood == i,
                  label: _moodLabels[i],
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _mood = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _mood == i
                            ? scheme.primaryContainer
                            : scheme.outlineVariant.withValues(alpha: .25),
                        border: Border.all(
                          color: _mood == i
                              ? scheme.primary
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: AnimatedScale(
                        scale: _mood == i ? 1.2 : 1,
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          _moods[i],
                          style: const TextStyle(fontSize: 26),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: ScaleTransition(
                        scale: CurvedAnimation(
                          parent: _pop,
                          curve: Curves.elasticOut,
                        ),
                        child: FadeTransition(
                          opacity: CurvedAnimation(
                            parent: _pop,
                            curve: const Interval(0, .4),
                          ),
                          child: SizedBox(width: double.infinity, child: card),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: widget.onDone,
                    child: const Text('Done'),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: widget.onRepeat,
                    icon: const Icon(Icons.replay),
                    label: const Text('Do it again'),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Confetti sits on top and never blocks taps.
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _ConfettiPainter(_confetti, _pieces, palette),
            ),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(height: 6),
          Text(
            value,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _Piece {
  _Piece(math.Random r)
    : angle = -math.pi * (.12 + .76 * r.nextDouble()),
      speed = 340 + r.nextDouble() * 560,
      size = 6 + r.nextDouble() * 7,
      spin = (r.nextDouble() - .5) * 14,
      phase = r.nextDouble() * 6.28,
      color = r.nextInt(6),
      round = r.nextBool();

  final double angle, speed, size, spin, phase;
  final int color;
  final bool round;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t, this.pieces, this.palette) : super(repaint: t);

  final Animation<double> t;
  final List<_Piece> pieces;
  final List<Color> palette;

  static const _seconds = 3.4;
  static const _drag = 2.2;
  static const _gravity = 720.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (t.value == 0 || t.value == 1) return;
    final sec = t.value * _seconds;
    final travel = (1 - math.exp(-_drag * sec)) / _drag;
    final ox = size.width / 2, oy = size.height * .30;
    final fade = sec > 2.5 ? (1 - (sec - 2.5) / (_seconds - 2.5)) : 1.0;
    if (fade <= 0) return;

    for (final p in pieces) {
      final x = ox + math.cos(p.angle) * p.speed * travel;
      final y =
          oy + math.sin(p.angle) * p.speed * travel + .5 * _gravity * sec * sec;
      if (y > size.height + 20) continue;
      final paint = Paint()
        ..color = palette[p.color % palette.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.phase + p.spin * sec);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size / 2, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.size,
              height: p.size * .55,
            ),
            const Radius.circular(2),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
