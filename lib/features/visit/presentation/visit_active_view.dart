import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import 'stress_level_chip.dart';
import 'visit_scene.dart';

/// While the person is at the place (canvas option A): the breathing and
/// grounding exercises come first, the starting stress score sits in a small
/// chip, and the time spent is a quiet line above End visit.
class VisitActiveView extends StatelessWidget {
  const VisitActiveView({
    super.key,
    required this.placeName,
    required this.elapsed,
    required this.onEnd,
    required this.onCancel,
    this.preScore,
    this.onExercise,
  });

  final String placeName;

  /// Already formatted, e.g. "32:14".
  final String elapsed;

  /// The PSS-4 total from the questions on arrival, when known.
  final int? preScore;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  /// Start tapped on 'breathing' or 'grounding' (counted for the summary).
  final ValueChanged<String>? onExercise;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final score = preScore;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              NatureScene(height: top + 240, sunAt: const Offset(0.82, 0.5)),
              ListView(
                padding: EdgeInsets.fromLTRB(16, top, 16, 16),
                children: [
                  const Center(child: SceneEyebrow("You're here")),
                  const SizedBox(height: 4),
                  Text(
                    'Take a moment for yourself',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: eco.greenInk,
                    ),
                  ),
                  if (score != null) ...[
                    const SizedBox(height: 12),
                    Center(child: StressScoreChip(score: score)),
                  ],
                  const SizedBox(height: 20),
                  FadeUp(
                    delay: const Duration(milliseconds: 120),
                    child: _ExerciseCard(
                      leading: const _BreathingDot(),
                      title: 'Breathing',
                      text:
                          'Breathe in for 4, out for 6. Slows your heart and '
                          'calms your mind.',
                      minutes: '1 min',
                      onStart: () {
                        onExercise?.call('breathing');
                        context.push('/activities/breathing');
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  FadeUp(
                    delay: const Duration(milliseconds: 220),
                    child: _ExerciseCard(
                      leading: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: eco.mintLight,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.spa_outlined,
                          color: eco.accent,
                          size: 28,
                        ),
                      ),
                      title: 'Grounding',
                      text: 'Notice what is around you, one sense at a time.',
                      minutes: '2 min',
                      extra: const _GroundingSteps(),
                      onStart: () {
                        onExercise?.call('grounding');
                        context.push('/activities/grounding');
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: 'Time spent at $placeName: $elapsed',
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.schedule,
                          size: 16,
                          color: eco.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Time here: ',
                          style: TextStyle(color: eco.textSecondary),
                        ),
                        Text(
                          elapsed,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: eco.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: onEnd,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: const Text('End visit'),
                ),
                TextButton(
                  onPressed: onCancel,
                  child: const Text('Cancel visit'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One exercise: a picture, the name, a line about it, and Start.
class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({
    required this.leading,
    required this.title,
    required this.text,
    required this.minutes,
    required this.onStart,
    this.extra,
  });

  final Widget leading;
  final String title;
  final String text;
  final String minutes;
  final VoidCallback onStart;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return SceneCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: eco.greenInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: eco.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?extra,
          const SizedBox(height: 12),
          Row(
            children: [
              Semantics(
                button: true,
                label: 'Start $title',
                excludeSemantics: true,
                child: FilledButton.icon(
                onPressed: onStart,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('Start'),
              ),
              ),
              const SizedBox(width: 10),
              Text(minutes, style: TextStyle(color: eco.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The breathing card's picture: a circle that slowly grows and shrinks
/// (in 4 s, out 6 s). Still when the phone asks for less motion.
class _BreathingDot extends StatefulWidget {
  const _BreathingDot();

  @override
  State<_BreathingDot> createState() => _BreathingDotState();
}

class _BreathingDotState extends State<_BreathingDot>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0.4;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 0 to 1 over a breath: up in the first 40 % (in), down after (out).
  static double _size(double t) => t < 0.4
      ? Curves.easeInOut.transform(t / 0.4)
      : 1 - Curves.easeInOut.transform((t - 0.4) / 0.6);

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: eco.accent.withValues(alpha: 0.25)),
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Transform.scale(
              scale: 0.6 + 0.4 * _size(_controller.value),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      eco.accent.withValues(alpha: 0.45),
                      eco.accent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Icon(Icons.air, color: Colors.white, size: 26),
        ],
      ),
    );
  }
}

/// 5 see · 4 touch · 3 hear · 2 smell · 1 taste.
class _GroundingSteps extends StatelessWidget {
  const _GroundingSteps();

  static const _steps = [
    (Icons.visibility_outlined, '5', 'see'),
    (Icons.back_hand_outlined, '4', 'touch'),
    (Icons.hearing, '3', 'hear'),
    (Icons.air, '2', 'smell'),
    (Icons.local_cafe_outlined, '1', 'taste'),
  ];

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          for (final (i, (icon, n, sense)) in _steps.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Semantics(
                label: '$n things you can $sense',
                child: ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: eco.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Icon(icon, size: 18, color: eco.accent),
                        const SizedBox(height: 2),
                        Text(
                          n,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: eco.greenInk,
                          ),
                        ),
                        Text(
                          sense,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: eco.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
