import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../data/stress_repository.dart';
import '../domain/stress_models.dart';
import '../domain/stress_points.dart';
import 'stress_over_time.dart';
import 'stress_widgets.dart';

/// Stress history: the chart over time, then every score (stress checks
/// and the before / after scores of visits), newest first.
class StressHistoryScreen extends ConsumerWidget {
  const StressHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final checks = ref.watch(stressChecksProvider);
    final visits = ref.watch(dashboardProvider).value?.recent ?? const [];

    return Scaffold(
      backgroundColor: eco.background,
      appBar: AppBar(
        backgroundColor: eco.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('Stress history'),
      ),
      body: checks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load your stress history.',
                style: TextStyle(color: eco.textSecondary),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(stressChecksProvider),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        data: (list) {
          final points = stressPoints(list, visits);
          return RefreshIndicator(
            onRefresh: () async {
              ref
                ..invalidate(stressChecksProvider)
                ..invalidate(dashboardProvider);
              await ref.read(stressChecksProvider.future);
            },
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                24 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: eco.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: eco.cardBorder),
                  ),
                  child: StressOverTime(
                    checks: list,
                    visits: visits,
                    showHistoryLink: false,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'All scores',
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 16),
                    fontWeight: FontWeight.w800,
                    color: eco.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (points.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No scores yet. Do a stress check or finish a visit.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: eco.textSecondary),
                    ),
                  ),
                for (final p in points) _Row(point: p),
                const SizedBox(height: 12),
                Center(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(180, 48),
                    ),
                    onPressed: () => context.push('/stress-check'),
                    child: const Text('Check my stress'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.point});

  final StressPoint point;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final color = stressColor(point.score);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${point.score}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: eco.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatShortDate(point.at)}, ${formatTime(point.at)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: eco.textPrimary,
                  ),
                ),
                Text(
                  point.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
                ),
              ],
            ),
          ),
          if (point.kind != StressPointKind.check)
            Icon(Icons.park_outlined, size: 18, color: eco.accent),
        ],
      ),
    );
  }
}
