import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../home/presentation/streak_status.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/presentation/run_list_tile.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_models.dart';
import 'reduction_chart.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(dashboardProvider);
    try {
      await ref.read(dashboardProvider.future);
    } catch (_) {
      // The error state is shown by the screen itself.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dashboardProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: async.when(
          loading: () => const DashboardSkeleton(),
          error: (e, _) {
            debugPrint('Dashboard error: $e');
            return Center(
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

class _Content extends StatelessWidget {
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
  Widget build(BuildContext context) {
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

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      // Bottom padding keeps the last item clear of the nav bar and + button.
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
      children: [
        Text(
          'Your progress',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'How time in nature is adding up.',
          style: textTheme.bodyMedium?.copyWith(color: scheme.outline),
        ),
        const SizedBox(height: 16),

        // The streak is the habit that brings people back, so it gets the
        // one big, dark panel. Everything else stays quiet around it.
        _StreakHero(
          streak: shownStreak(streakStatus, data.streakCount),
          longest: data.longestStreak,
          hasVisits: data.totalVisits > 0,
          status: streakStatus,
          now: now,
          visitedDates: visitedDates,
          timeLeft: streakTimeLeft(lastVisit) == null
              ? null
              : formatTimeLeft(streakTimeLeft(lastVisit)!),
        ),
        const SizedBox(height: 12),

        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _FeatureTile(
                  icon: Icons.self_improvement,
                  value: _avgText,
                  label: 'Avg stress reduction',
                  note: data.bestReduction == null
                      ? 'Shows after your first check-in'
                      : 'Best visit: $_bestText',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _FeatureTile(
                  icon: Icons.schedule,
                  value: _outdoorsText,
                  label: 'Time outdoors',
                  note: data.totalVisits == 0
                      ? 'Starts with your first visit'
                      : 'Across all visits',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        _TotalsStrip(
          items: [
            _Total(
              icon: Icons.park,
              value: '${data.totalVisits}',
              label: data.totalVisits == 1 ? 'Visit' : 'Visits',
            ),
            _Total(
              icon: Icons.place,
              value: '${data.distinctPlaces}',
              label: data.distinctPlaces == 1 ? 'Place' : 'Places',
            ),
            _Total(
              icon: Icons.spa,
              value: '${data.activitiesDone}',
              label: data.activitiesDone == 1 ? 'Activity' : 'Activities',
            ),
          ],
        ),
        const SizedBox(height: 24),

        const _SectionHeader(title: 'Stress change by visit'),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chartValues.isEmpty
                      ? 'Finish a visit and your scores will show up here.'
                      : 'Last ${chartValues.length} '
                            '${chartValues.length == 1 ? 'visit' : 'visits'}. '
                            'Bars above the line mean your stress went down.',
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
        const SizedBox(height: 24),
        const _RunsSection(),
        const SizedBox(height: 24),
        const _SectionHeader(title: 'Recent visits'),
        const SizedBox(height: 8),
        if (data.recent.isEmpty) const _NoVisitsCard(),
        if (data.recent.isNotEmpty)
          for (final v in data.recent.take(10)) _VisitTile(visit: v),
        const SizedBox(height: 16),
        Text(
          'EcoWell is a wellness tool, not a medical assessment.',
          textAlign: TextAlign.center,
          style: textTheme.bodySmall,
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
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Dark green panel: streak count, longest streak, and a 7-day week calendar.
class _StreakHero extends StatelessWidget {
  const _StreakHero({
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

  static const _ember = Color(0xFFFFA45B);
  static const _deep = Color(0xFF143D2B);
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
    final today = DateUtils.dateOnly(now);
    final monday = today.subtract(Duration(days: now.weekday - 1));
    final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
    final visitedCount = days.where(visitedDates.contains).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B4D36), _deep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: _deep.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Icon(Icons.local_fire_department, color: _ember, size: 34),
              const SizedBox(width: 6),
              Text(
                '$streak',
                style: const TextStyle(
                  fontFamily: 'serif',
                  fontSize: 56,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'day streak',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Icon(
                    Icons.emoji_events,
                    color: AppColors.mintGreen,
                    size: 20,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Best $longest',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Today · ${formatFullDate(now)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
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
          Text(
            _caption,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              height: 1.35,
            ),
          ),
        ],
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
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            color: isToday ? AppColors.mintGreen : Colors.white70,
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
            color: isVisited
                ? AppColors.mintGreen
                : Colors.white.withValues(alpha: 0.12),
            border: isToday || isPending
                ? Border.all(
                    color: AppColors.mintGreen,
                    width: isPending ? 1.5 : 2,
                  )
                : null,
          ),
          child: isVisited
              ? const Icon(Icons.check, size: 18, color: _StreakHero._deep)
              : Text(
                  '${date.day}',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
        ),
      ],
    );
  }
}

/// A large stat with room for one line of context.
class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.value,
    required this.label,
    required this.note,
  });

  final IconData icon;
  final String value;
  final String label;
  final String note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(height: 12),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note,
              style: textTheme.bodySmall?.copyWith(color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _Total {
  const _Total({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;
}

/// Counts that rarely need attention, in one card instead of three.
class _TotalsStrip extends StatelessWidget {
  const _TotalsStrip({required this.items});

  final List<_Total> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: IntrinsicHeight(
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: scheme.outlineVariant,
                  ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(items[i].icon, size: 20, color: scheme.primary),
                      const SizedBox(height: 6),
                      Text(
                        items[i].value,
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(items[i].label, style: textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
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
            child: const Text('See all'),
          ),
        ),
        const SizedBox(height: 4),
        async.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) {
            debugPrint('Dashboard runs error: $e');
            return const SizedBox.shrink();
          },
          data: (runs) {
            if (runs.isEmpty) return const _NoRunsCard();
            return Column(
              children: [
                for (final run in runs.take(3)) RunListTile(record: run),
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
    return Card(
      margin: EdgeInsets.zero,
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
    return Card(
      margin: EdgeInsets.zero,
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
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final r = visit.reduction;
    final color = r > 0
        ? scheme.primary
        : (r < 0 ? scheme.error : scheme.outline);
    final d = visit.duration;

    final parts = [
      formatShortDate(visit.entryTime),
      formatTime(visit.entryTime),
      if (d != null) formatDuration(d.inSeconds.toDouble()),
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(
            r > 0
                ? Icons.trending_down
                : (r < 0 ? Icons.trending_up : Icons.trending_flat),
            color: color,
          ),
        ),
        title: Text(visit.placeName),
        subtitle: Text(parts.join(' \u00b7 ')),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              r > 0 ? '+$r' : '$r',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              '${visit.preScore} \u2192 ${visit.postScore}',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
