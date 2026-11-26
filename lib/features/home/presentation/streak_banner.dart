import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/responsive.dart';
import 'streak_status.dart';

/// Full streak card. It answers three questions: how long is my streak, is it
/// safe today, and (if it ended) what happened and what to do next.
///
/// `streak` is the stored number. The banner decides what to show from
/// [status], so a missed day reads as "ended" even if the stored number has
/// not been reset yet.
class StreakBanner extends StatelessWidget {
  final int streak;
  final StreakStatus status;

  /// Longest streak so far. Only used to soften the "ended" message.
  final int longest;

  /// When the last visit started. The 24-hour countdown runs from here.
  final DateTime? lastVisit;

  const StreakBanner({
    super.key,
    required this.streak,
    this.status = StreakStatus.unknown,
    this.longest = 0,
    this.lastVisit,
  });

  @override
  Widget build(BuildContext context) {
    final lost = status == StreakStatus.lost;
    final shown = shownStreak(status, streak);
    final leftDuration = streakTimeLeft(lastVisit);
    final left = leftDuration == null ? '24 h' : formatTimeLeft(leftDuration);

    final String headline;
    final String body;
    switch (status) {
      case StreakStatus.lost:
        headline =
            streak > 0 ? 'Your $streak-day streak ended' : 'Your streak ended';
        body = 'More than 24 hours passed without a visit. '
            'Visit a green space today to start a new one.';
      case StreakStatus.atRisk:
        headline = 'Keep your $shown-day streak';
        body = 'Visit a green space within $left to keep it.';
      case StreakStatus.doneToday:
        headline = '$shown-day streak';
        body = 'Done for today. Visit again within $left to keep it going.';
      case StreakStatus.none:
        headline = 'Start your streak';
        body = 'Finish a visit to begin. Visit again within 24 hours to keep it going.';
      case StreakStatus.unknown:
        headline = shown > 0 ? '$shown-day streak' : 'Start your streak';
        body = shown > 0
            ? 'Visit a green space each day to keep it going.'
            : 'Finish a visit today and your streak begins.';
    }

    final showDots = !lost && (shown > 0 || status == StreakStatus.atRisk);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(Responsive.size(context, 14)),
      decoration: BoxDecoration(
        color: lost ? AppColors.surfaceMuted : AppColors.orangeLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: lost
              ? AppColors.cardBorder
              : AppColors.streakOrange.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.local_fire_department,
                color: lost ? AppColors.textTertiary : AppColors.streakOrange,
                size: 30,
              ),
              SizedBox(width: Responsive.size(context, 10)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 16),
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: Responsive.size(context, 2)),
                    Text(
                      body,
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 12.5),
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showDots) ...[
            SizedBox(height: Responsive.size(context, 12)),
            _Dots(filled: shown, pendingToday: status == StreakStatus.atRisk),
          ],
          if (lost && longest > 0) ...[
            SizedBox(height: Responsive.size(context, 10)),
            Text(
              'Your best is $longest ${longest == 1 ? 'day' : 'days'}. '
              'You can beat it.',
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 12.5),
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Seven days. Filled dots are streak days. When the streak is at risk the
/// next dot is outlined: that is today, still waiting for a visit.
class _Dots extends StatelessWidget {
  final int filled;
  final bool pendingToday;
  const _Dots({required this.filled, required this.pendingToday});

  @override
  Widget build(BuildContext context) {
    final count = filled > 7 ? 7 : filled;
    return Semantics(
      label: '$count of 7 days',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < count
                      ? AppColors.streakOrange
                      : AppColors.streakOrange.withValues(alpha: 0.16),
                  border: (pendingToday && i == count)
                      ? Border.all(color: AppColors.streakOrange, width: 2)
                      : null,
                ),
                child: i < count
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}