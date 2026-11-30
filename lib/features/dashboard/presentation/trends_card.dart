import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../domain/dashboard_models.dart';
import '../domain/wellness_trends.dart';
import 'dashboard_card.dart';

/// Weekly and monthly average Stress Reduction Score (FR-05 trends), each
/// compared with the period before.
class TrendsCard extends StatelessWidget {
  const TrendsCard({super.key, required this.visits, required this.now});

  final List<VisitRecord> visits;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = wellnessTrends(visits, now);
    return DashboardCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Average stress reduction',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.eco.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _Period('This week', t.thisWeek, t.lastWeek)),
                const SizedBox(width: 16),
                Expanded(
                  child: _Period('This month', t.thisMonth, t.lastMonth),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Period extends StatelessWidget {
  const _Period(this.label, this.current, this.previous);

  final String label;
  final PeriodAverage current;
  final PeriodAverage previous;

  @override
  Widget build(BuildContext context) {
    final now = current.average;
    final before = previous.average;
    final String compare;
    var compareColor = context.eco.textSecondary;
    if (now == null) {
      compare = 'No visits yet';
    } else if (before == null) {
      compare = '${current.visits} visit(s)';
    } else {
      final diff = now - before;
      if (diff.abs() < 0.05) {
        compare = 'Same as before';
      } else {
        compare = '${diff > 0 ? '+' : ''}${diff.toStringAsFixed(1)} vs before';
        compareColor = diff > 0 ? context.eco.accent : AppColors.scoreLow;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: context.eco.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          now == null ? '-' : now.toStringAsFixed(1),
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: context.eco.textPrimary,
          ),
        ),
        Text(
          compare,
          style: TextStyle(
            fontSize: 12,
            fontWeight: compareColor == context.eco.textSecondary
                ? FontWeight.w400
                : FontWeight.w600,
            color: compareColor,
          ),
        ),
      ],
    );
  }
}
