import 'package:flutter/material.dart';

import '../../../core/constants/pss4.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import 'stress_charts.dart';
import 'visit_scene.dart';

/// Shown once after the "before" questions: the starting stress score on the
/// stress hill. The score is the same PSS-4 total the visit saves.
class VisitBaselineView extends StatelessWidget {
  const VisitBaselineView({
    super.key,
    required this.placeName,
    required this.preAnswers,
    required this.onStart,
  });

  final String placeName;
  final List<int> preAnswers;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final score = pss4Total(preAnswers);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(0, top, 0, 16),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FadeUp(child: SceneEyebrow('Starting point')),
                    const SizedBox(height: 6),
                    FadeUp(
                      delay: const Duration(milliseconds: 80),
                      child: Text.rich(
                        TextSpan(
                          text: 'Your starting point is ',
                          children: [
                            TextSpan(
                              text: '$score of 16',
                              style: const TextStyle(color: Color(0xFFE08A3C)),
                            ),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 27,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: eco.greenInk,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FadeUp(
                      delay: const Duration(milliseconds: 160),
                      child: Text(
                        'Think of stress as a hill. Spend time at $placeName '
                        'and we will see how far down it goes.',
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: eco.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              StressHill(score: score),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                child: Text(
                  '0 is the calmest, 16 is the most stress. Before you go, '
                  "you'll answer the same 4 questions.",
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: eco.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(
              onPressed: onStart,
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
                  Text('Start visit'),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward, size: 20),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
