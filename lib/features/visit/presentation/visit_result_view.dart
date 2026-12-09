import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/crisis_contacts_card.dart';
import '../domain/stress_band.dart';
import '../domain/visit_models.dart';
import 'stress_level_chip.dart';
import 'visit_scene.dart';

/// Before vs after for a finished visit: the Stress Reduction Score, its band,
/// the before → after line, the streak, the AI coach's note and, when stress
/// is high, support contacts. Numbers come straight from [result].
class VisitResultView extends StatelessWidget {
  const VisitResultView({
    super.key,
    required this.result,
    required this.onContinue,
    this.pendingSync = false,
    this.aiSummary,
    this.aiSummaryLoading = false,
  });

  final VisitResult result;
  final VoidCallback onContinue;

  /// True when the visit was saved on the phone and is waiting for the
  /// connection to reach the server.
  final bool pendingSync;

  /// The AI coach's short note about this visit (null = none).
  final String? aiSummary;

  /// True while the note is being written.
  final bool aiSummaryLoading;

  String get _message {
    final r = result.stressReductionScore;
    if (r > 0) {
      return 'Your stress score dropped by $r ${r == 1 ? 'point' : 'points'}. '
          'Nice work taking time for yourself.';
    }
    if (r == 0) {
      return 'No change this time. Staying a little longer outdoors, or '
          'trying a breathing exercise, may help.';
    }
    return 'Your score went up by ${-r} ${r == -1 ? 'point' : 'points'}. '
        'That can happen. Be gentle with yourself.';
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final r = result.stressReductionScore;
    final band = StressBand.of(r);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bandColor = r > 0
        ? eco.accent
        : r == 0
        ? eco.textSecondary
        : eco.warningText;
    final bandFill = r > 0
        ? eco.mintLight
        : r == 0
        ? eco.surfaceMuted
        : eco.orangeLight;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(24, top, 24, 16),
            children: [
              const FadeUp(child: SceneEyebrow('Stress reduction')),
              const SizedBox(height: 4),
              Semantics(
                label:
                    'Stress Reduction Score ${r > 0 ? 'plus ' : ''}$r. '
                    '${band.label}.',
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      _CountUp(value: r, color: eco.greenInk),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          r > 0
                              ? (r == 1 ? 'point calmer' : 'points calmer')
                              : r == 0
                              ? 'no change'
                              : (r == -1 ? 'point higher' : 'points higher'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: eco.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FadeUp(
                delay: const Duration(milliseconds: 150),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: bandFill,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.eco_outlined, size: 15, color: bandColor),
                        const SizedBox(width: 6),
                        Text(
                          band.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: bandColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                band.description,
                style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
              ),
              const SizedBox(height: 16),
              FadeUp(
                delay: const Duration(milliseconds: 220),
                child: StressLevelsCard(
                  before: result.preScore,
                  after: result.postScore,
                ),
              ),
              const SizedBox(height: 16),
              FadeUp(
                delay: const Duration(milliseconds: 300),
                child: Text(
                  _message,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.5,
                    color: eco.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeUp(
                delay: const Duration(milliseconds: 380),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: context.isDarkMode
                        ? const Color(0xFF3A2F14)
                        : const Color(0xFFFFF4D6),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.local_fire_department,
                        color: AppColors.streakOrange,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text:
                                    '${result.streakCount}-day streak',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              TextSpan(
                                text:
                                    ' · longest ${result.longestStreak} '
                                    '${result.longestStreak == 1 ? 'day' : 'days'}',
                              ),
                            ],
                          ),
                          style: TextStyle(color: eco.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (aiSummaryLoading || aiSummary != null) ...[
                const SizedBox(height: 12),
                _AiSummaryCard(summary: aiSummary),
              ],
              if (needsSupportContacts(
                postScore: result.postScore,
                reduction: r,
              )) ...[
                const SizedBox(height: 12),
                const CrisisContactsCard(
                  message:
                      'Your stress score is high right now. Talking to someone '
                      'can help. These lines are free and confidential.',
                ),
              ],
              if (pendingSync) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: eco.infoLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cloud_off, size: 20, color: eco.infoText),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Saved on this phone. Your visit and scores will be '
                          'synced when you are back online.',
                          style: TextStyle(fontSize: 13, color: eco.infoText),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: onContinue,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Continue'),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward, size: 20),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Scores go from 0 to 16; lower is calmer. EcoWell is a '
                  'wellness tool, not a medical assessment.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: eco.textTertiary),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The score counting up (or down) from 0, with its sign.
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.color});

  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? value.toDouble() : 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        final n = v.round();
        return Text(
          n > 0 ? '+$n' : '$n',
          style: TextStyle(
            fontSize: 58,
            height: 1,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
      },
    );
  }
}

/// The AI coach's note on the result screen (a short line while it loads).
class _AiSummaryCard extends StatelessWidget {
  const _AiSummaryCard({required this.summary});

  final String? summary;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final text = summary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.auto_awesome, color: eco.accent, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                text ?? 'Writing a short note about your visit…',
                key: ValueKey(text),
                style: TextStyle(
                  height: 1.45,
                  color: text == null ? eco.textSecondary : eco.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "When you arrived 8 · Moderate stress → When you left 4 · Low stress",
/// what those levels mean, and a small legend. No "of 16".
class StressLevelsCard extends StatelessWidget {
  const StressLevelsCard({super.key, required this.before, required this.after});

  final int before;
  final int after;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final a = StressLevel.of(before);
    final b = StressLevel.of(after);
    return SceneCard(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _ScoreWithLevel(
                  caption: 'When you arrived',
                  score: before,
                  level: a,
                ),
              ),
              ExcludeSemantics(
                child: Icon(Icons.arrow_forward, color: eco.textTertiary),
              ),
              Expanded(
                child: _ScoreWithLevel(
                  caption: 'When you left',
                  score: after,
                  level: b,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'What ${a == b ? 'this means' : 'these mean'}',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: eco.greenInk,
            ),
          ),
          const SizedBox(height: 6),
          for (final level in {a, b})
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: level.label,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: stressLevelColor(context, level),
                      ),
                    ),
                    TextSpan(text: ' · ${level.meaning}'),
                  ],
                ),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: eco.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (i, level) in StressLevel.values.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      color: stressLevelColor(
                        context,
                        level,
                      ).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      level.range,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: eco.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ScoreWithLevel extends StatelessWidget {
  const _ScoreWithLevel({
    required this.caption,
    required this.score,
    required this.level,
  });

  final String caption;
  final int score;
  final StressLevel level;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final color = stressLevelColor(context, level);
    return Semantics(
      label: '$caption: $score, ${level.label}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Text(
              caption.toUpperCase(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: eco.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$score',
              style: TextStyle(
                fontSize: 40,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: eco.greenInk,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                level.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
