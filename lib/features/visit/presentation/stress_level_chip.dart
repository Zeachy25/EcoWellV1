import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';
import '../domain/stress_band.dart';

/// Colour of a stress level: green for low, amber for moderate, red-orange
/// for high.
Color stressLevelColor(BuildContext context, StressLevel level) {
  final eco = context.eco;
  return switch (level) {
    StressLevel.low => eco.accent,
    StressLevel.moderate => const Color(0xFFC98A2B),
    StressLevel.high => eco.warningText,
  };
}

/// "Your stress score: 8 · Moderate stress" (no "of 16").
class StressScoreChip extends StatelessWidget {
  const StressScoreChip({super.key, required this.score});

  final int score;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final level = StressLevel.of(score);
    return Semantics(
      label: 'Your stress score: $score, ${level.label}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: eco.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(16),
            boxShadow: eco.cardShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.speed_rounded,
                size: 18,
                color: stressLevelColor(context, level),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Your stress score: '),
                      TextSpan(
                        text: '$score · ${level.label}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: eco.greenInk,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(fontSize: 13.5, color: eco.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
