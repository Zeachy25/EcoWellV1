import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/theme/status_bar.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../home/presentation/streak_status.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/presentation/run_list_tile.dart';
import '../../stress/data/stress_repository.dart';
import '../../stress/presentation/stress_over_time.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_models.dart';
import 'dashboard_card.dart';
import 'export_summary.dart';
import 'reduction_chart.dart';
import 'trends_card.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref
      ..invalidate(dashboardProvider)
      ..invalidate(stressChecksProvider);
    try {
      await ref.read(dashboardProvider.future);
    } catch (_) {
      // The error state is shown by the screen itself.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dashboardProvider);

    // No top SafeArea: the gradient hero draws under the status bar and pads
    // itself. Loading and error states add their own SafeArea.
    return StatusBarStyle(
      darkBackground: true,
      child: Scaffold(
        body: async.when(
          loading: () => const SafeArea(child: DashboardSkeleton()),
          error: (e, _) {
            logDebug('Dashboard error: $e');
            return SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off, size: 64),
                      const SizedBox(height: 16),
                      const Text(
                        'Could not load your dashboard. '
                        'Check your connection and try again.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => _refresh(ref),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          data: (d) => RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: _Content(data: d),
          ),
        ),
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({required this.data});

  final DashboardData data;

  String get _bestText {
    final b = data.bestReduction;
    if (b == null) return '-';
    return b > 0 ? '+$b' : '$b';
  }

  String get _avgText {
    final a = data.avgReduction;
    if (a == null) return '-';
    return '${a > 0 ? '+' : ''}${a.toStringAsFixed(1)}';
  }

  /// formatDuration() rounds up to "< 1 min", so show a plain zero instead.
  String get _outdoorsText => data.totalMinutes <= 0
      ? '0 min'
      : formatDuration(data.totalMinutes * 60.0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {    final stressChecks = ref.watch(stressChecksProvider).value ?? const [];

    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    // A missed day ends the streak even if the stored number is not reset yet.
    DateTime? lastVisit;
    if (data.recent.isNotEmpty) {
      lastVisit = data.recent
          .map((v) => v.entryTime)
          .reduce((a, b) => a.isAfter(b) ? a : b);
    }
    final streakStatus = streakStatusFor(
      streak: data.streakCount,
      longest: data.longestStreak,
      lastVisit: lastVisit,
    );

    final now = DateTime.now();
    final visitedDates = <DateTime>{
      for (final visit in data.recent) DateUtils.dateOnly(visit.entryTime),
    };
    if (streakStatus == StreakStatus.doneToday) {
      visitedDates.add(DateUtils.dateOnly(now));
    }

    // Chart: last 10 visits, oldest on the left.
    final chartVisits = data.recent.take(10).toList().reversed.toList();
    final chartValues = [for (final v in chartVisits) v.reduction];

    final streakShown = shownStreak(streakStatus, data.streakCount);
    final left = streakTimeLeft(lastVisit);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      // Bottom padding keeps the last item clear of the nav bar and + button.
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        _Hero(
          topInset: MediaQuery.paddingOf(context).top,
          avg: _avgText,
          best: data.bestReduction == null ? null : _bestText,
          streak: streakShown,
          outdoors: _outdoorsText,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TotalsBars(
                items: [
                  _Total(
                    value: data.totalVisits,
                    label: data.totalVisits == 1 ? 'Visit' : 'Visits',
                    color: AppColors.streakOrange,
                  ),
                  _Total(
                    value: data.distinctPlaces,
                    label: data.distinctPlaces == 1 ? 'Place' : 'Places',
                    color: AppColors.emerald,
                  ),
                  _Total(
                    value: data.activitiesDone,
                    label: data.activitiesDone == 1 ? 'Activity' : 'Activities',
                    color: AppColors.jade,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _WeekCard(
                streak: streakShown,
                longest: data.longestStreak,
                hasVisits: data.totalVisits > 0,
                status: streakStatus,
                now: now,
                visitedDates: visitedDates,
                timeLeft: left == null ? null : formatTimeLeft(left),
              ),
              const SizedBox(height: 24),
              DashboardCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: YourStressCard(
                    checks: stressChecks,
                    visits: data.recent,
                    byVisit: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      const SizedBox(height: 4),
                      Text(
                        chartValues.isEmpty
                            ? 'Finish a visit and your scores will show up here.'
                            : 'Last ${chartValues.length} '
                                  '${chartValues.length == 1 ? 'visit' : 'visits'}. '
                                  'Bars above the line mean your stress went down.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      if (chartValues.isEmpty)
                        SizedBox(
                          height: 120,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bar_chart,
                                  size: 40,
                                  color: scheme.outline,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'No visits recorded yet',
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: scheme.outline,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ReductionChart(values: chartValues),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const _RunsSection(),
              const SizedBox(height: 24),
              if (data.recent.isNotEmpty) ...[
                TrendsCard(visits: data.recent, now: now),
                const SizedBox(height: 24),
              ],
              const _SectionHeader(title: 'Recent visits'),
              const SizedBox(height: 8),
              if (data.recent.isEmpty) const _NoVisitsCard(),
              if (data.recent.isNotEmpty)
                for (final v in data.recent.take(10)) _VisitTile(visit: v),
              const SizedBox(height: 24),
              const Center(child: ExportSummaryButton()),
              const SizedBox(height: 16),
              Text(
                'EcoWell is a wellness tool, not a medical assessment.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: 'serif',
            fontSize: 20,
            color: context.eco.textPrimary,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Gradient header: streak on the left, average stress reduction in the ring,
/// time outdoors on the right. The bottom edge is a rounded "sheet" lip.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.topInset,
    required this.avg,
    required this.best,
    required this.streak,
    required this.outdoors,
  });

  final double topInset;
  final String avg;
  final String? best;
  final int streak;
  final String outdoors;

  static const _base = AppColors.forestDark;
  // Soft brand-color blobs over the dark forest base (drawn at 60% so white
  // text stays readable).
  static const _blobs = <(Alignment, Color)>[
    (Alignment(-0.76, -0.64), Color.fromARGB(255, 93, 248, 171)),
    (Alignment(0.84, -0.40), AppColors.emerald),
    (Alignment(-0.80, 0.84), Color.fromARGB(255, 4, 187, 126)),
    (Alignment(0.76, 0.90), Color.fromARGB(255, 96, 241, 162)),
  ];
  static const _serif = 'serif';

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: _base)),
        for (final b in _blobs)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: b.$1,
                  radius: 0.75,
                  colors: [
                    b.$2.withValues(alpha: 0.6),
                    b.$2.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, topInset + 16, 20, 44),
          child: Column(
            children: [
              const Text(
                'EcoWell',
                style: TextStyle(
                  fontFamily: _serif,
                  fontSize: 24,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: _HeroStat(value: '$streak', label: 'DAY STREAK'),
                  ),
                  Semantics(
                    label: 'Average stress reduction $avg',
                    child: ExcludeSemantics(
                      child: Container(
                        width: 158,
                        height: 158,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.08),
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  avg,
                                  style: const TextStyle(
                                    fontFamily: _serif,
                                    fontSize: 54,
                                    height: 1,
                                    fontWeight: FontWeight.w300,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'AVG STRESS DROP',
                                style: TextStyle(
                                  fontSize: 9,
                                  letterSpacing: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _HeroStat(value: outdoors, label: 'OUTDOORS'),
                  ),
                ],
              ),
              if (best != null) ...[
                const SizedBox(height: 14),
                Text(
                  'BEST VISIT $best',
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: 22,
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: _Hero._serif,
              fontSize: 32,
              fontWeight: FontWeight.w300,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _Total {
  const _Total({required this.value, required this.label, required this.color});

  final int value;
  final String label;
  final Color color;
}

/// Visits, places and activities in one card, each with a colored bar.
class _TotalsBars extends StatelessWidget {
  const _TotalsBars({required this.items});

  final List<_Total> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return DashboardCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      items[i].label,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: items[i].color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${items[i].value} total',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// This week's calendar, the streak message and the best streak.
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.streak,
    required this.longest,
    required this.hasVisits,
    required this.status,
    required this.now,
    required this.visitedDates,
    this.timeLeft,
  });

  final int streak;
  final int longest;
  final bool hasVisits;
  final StreakStatus status;
  final DateTime now;
  final Set<DateTime> visitedDates;
  final String? timeLeft;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String get _caption {
    if (status == StreakStatus.lost) {
      return 'Your streak ended after 24 hours without a visit. A visit today starts a new one.';
    }
    if (status == StreakStatus.atRisk) {
      return 'Visit within ${timeLeft ?? '24 h'} to keep your streak.';
    }
    if (status == StreakStatus.doneToday) {
      return 'Done for today. Visit again within ${timeLeft ?? '24 h'} to keep it going.';
    }
    if (!hasVisits) {
      return 'Visit a green space and finish the check-in to start your streak.';
    }
    if (streak <= 0) return 'Visit a green space today to start a new streak.';
    if (streak >= 7) return 'A full week in a row. Keep it going.';
    final left = 7 - streak;
    return '$left more ${left == 1 ? 'day' : 'days'} to a full week.';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final today = DateUtils.dateOnly(now);
    final monday = today.subtract(Duration(days: now.weekday - 1));
    final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
    final visitedCount = days.where(visitedDates.contains).length;

    return DashboardCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Today · ${formatFullDate(now)}',
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Best $longest',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label:
                  'Week of ${formatShortDate(days.first)} to '
                  '${formatShortDate(days.last)}. '
                  '$visitedCount of 7 days visited. '
                  'Today is ${formatFullDate(now)}.',
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: _WeekDay(
                          label: _weekdays[i],
                          date: days[i],
                          isVisited: visitedDates.contains(days[i]),
                          isToday: days[i] == today,
                          isPending:
                              status == StreakStatus.atRisk && days[i] == today,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(_caption, style: textTheme.bodyMedium?.copyWith(height: 1.35)),
          ],
        ),
      ),
    );
  }
}

class _WeekDay extends StatelessWidget {
  const _WeekDay({
    required this.label,
    required this.date,
    required this.isVisited,
    required this.isToday,
    required this.isPending,
  });

  final String label;
  final DateTime date;
  final bool isVisited;
  final bool isToday;
  final bool isPending;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            color: isToday ? scheme.primary : scheme.onSurfaceVariant,
            fontSize: 10.5,
            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isVisited ? scheme.primary : scheme.surfaceContainerHighest,
            border: isToday || isPending
                ? Border.all(color: scheme.primary, width: isPending ? 1.5 : 2)
                : null,
          ),
          child: isVisited
              ? Icon(Icons.check, size: 18, color: scheme.onPrimary)
              : Text(
                  '${date.day}',
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
        ),
      ],
    );
  }
}

/// Recent Quick Runs, read from the phone so the section works offline.
class _RunsSection extends ConsumerWidget {
  const _RunsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(runHistoryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: 'Quick Runs',
          trailing: TextButton(
            onPressed: () => context.push('/runs'),
            style: TextButton.styleFrom(
              foregroundColor: context.eco.accent,
            ),
            child: const Text('See all'),
          ),
        ),
        const SizedBox(height: 4),
        async.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) {
            logDebug('Dashboard runs error: $e');
            return const SizedBox.shrink();
          },
          data: (runs) {
            if (runs.isEmpty) return const _NoRunsCard();
            return Column(
              children: [
                for (final run in runs.take(3))
                  RunListTile(
                    record: run,
                    onTap: () => context.push('/runs/detail', extra: run),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _NoRunsCard extends StatelessWidget {
  const _NoRunsCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return DashboardCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.directions_run, color: scheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Record a walk or run with Quick Run (the + button) '
                'and it will show up here.',
                style: textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder in the Recent visits list before the first finished visit.
class _NoVisitsCard extends StatelessWidget {
  const _NoVisitsCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return DashboardCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(Icons.park_outlined, color: scheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No visits yet. Your first finished visit will appear here.',
                style: textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitTile extends StatelessWidget {
  const _VisitTile({required this.visit});

  final VisitRecord visit;

  @override
  Widget build(BuildContext context) {
    final r = visit.reduction;
    final color = r > 0
        ? context.eco.accent
        : (r < 0 ? AppColors.scoreLow : context.eco.textTertiary);
    final bg = r > 0
        ? context.eco.mintLight
        : (r < 0
              ? AppColors.scoreLow.withValues(alpha: 0.12)
              : context.eco.surfaceMuted);
    final d = visit.duration;

    final parts = [
      formatShortDate(visit.entryTime),
      formatTime(visit.entryTime),
      if (d != null) formatDuration(d.inSeconds.toDouble()),
    ];

    return DashboardCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push('/visits/detail', extra: visit),
          child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(
                r > 0
                    ? Icons.trending_down
                    : (r < 0 ? Icons.trending_up : Icons.trending_flat),
                color: color,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visit.placeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.eco.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    parts.join(' \u00b7 '),
                    style: TextStyle(
                      fontSize: 12,
                      color: context.eco.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  r > 0 ? '+$r' : '$r',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                Text(
                  '${visit.preScore} \u2192 ${visit.postScore}',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.eco.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }
}
