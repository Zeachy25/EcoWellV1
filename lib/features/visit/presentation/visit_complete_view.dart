import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../domain/visit_models.dart';
import 'streak_popup.dart';
import 'visit_scene.dart';

/// The last screen of a visit: a reward, this week's visits and three numbers
/// from the visit. Confetti only when the streak just grew (the same rule the
/// streak popup used).
class VisitCompleteView extends StatelessWidget {
  const VisitCompleteView({
    super.key,
    required this.result,
    required this.minutes,
    required this.streakGrew,
    required this.onDone,
    this.onShare,
    this.onSummary,
  });

  final VisitResult result;
  final int minutes;
  final bool streakGrew;
  final VoidCallback onDone;

  /// "Share this visit". Null hides it (a visit still waiting to upload
  /// cannot be posted yet).
  final VoidCallback? onShare;

  /// Opens the visit summary (scores, the 4 answers, exercises used).
  final VoidCallback? onSummary;

  String get _subtitle {
    final r = result.stressReductionScore;
    if (r > 0) {
      return 'Your stress went down $r ${r == 1 ? 'point' : 'points'}.';
    }
    if (r == 0) return 'You took time for yourself today.';
    return 'Thank you for taking time outdoors today.';
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final r = result.stressReductionScore;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final stats = [
      ('$minutes min', 'in nature'),
      (
        r > 0 ? '+$r' : '$r',
        r > 0
            ? 'calmer'
            : r == 0
            ? 'change'
            : 'higher',
      ),
      (
        '${result.longestStreak} ${result.longestStreak == 1 ? 'day' : 'days'}',
        'best streak',
      ),
    ];

    return Stack(
      children: [
        NatureScene(height: top + 400, sunAt: const Offset(0.16, 0.3)),
        Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, top + 8, 16, 16),
                children: [
                  Center(child: _DayBadge(days: result.streakCount)),
                  const SizedBox(height: 18),
                  FadeUp(
                    delay: const Duration(milliseconds: 200),
                    child: Text(
                      'Visit complete!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.w800,
                        color: eco.greenInk,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FadeUp(
                    delay: const Duration(milliseconds: 280),
                    child: Text(
                      _subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: eco.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 110),
                  FadeUp(
                    delay: const Duration(milliseconds: 380),
                    child: SceneCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'This week',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: eco.greenInk,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const StreakWeekRow(),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              for (final (i, (value, label)) in stats.indexed) ...[
                                if (i > 0) const SizedBox(width: 10),
                                Expanded(
                                  child: _Stat(value: value, label: label),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onSummary != null) ...[
                      TextButton.icon(
                        onPressed: onSummary,
                        style: TextButton.styleFrom(
                          foregroundColor: eco.accent,
                          minimumSize: const Size.fromHeight(44),
                        ),
                        icon: const Icon(Icons.article_outlined),
                        label: const Text('See visit summary'),
                      ),
                      const SizedBox(height: 4),
                    ],
                    if (onShare != null) ...[
                      FilledButton.icon(
                        onPressed: onShare,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        icon: const Icon(Icons.ios_share),
                        label: const Text('Share this visit'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: onDone,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          foregroundColor: eco.accent,
                          side: BorderSide(color: eco.cardBorder, width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text('Done'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: onDone,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text('Done'),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (streakGrew) const Positioned.fill(child: StreakConfetti()),
      ],
    );
  }
}

/// White badge with the flame and "Day N", popping in.
class _DayBadge extends StatelessWidget {
  const _DayBadge({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: '$days-day streak',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0.3, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.elasticOut,
          builder: (context, s, child) =>
              Transform.scale(scale: s, child: child),
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: eco.surface,
              boxShadow: eco.cardShadow,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.local_fire_department,
                  size: 38,
                  color: AppColors.streakOrange,
                ),
                Text(
                  'Day $days',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: eco.greenInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: eco.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: eco.greenInk,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: eco.textSecondary),
          ),
        ],
      ),
    );
  }
}
