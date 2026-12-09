import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../dashboard/domain/dashboard_models.dart';
import '../../visit/domain/stress_band.dart';
import '../domain/stress_models.dart';
import '../domain/stress_points.dart';
import 'stress_widgets.dart';

enum StressRange {
  twoWeeks('2 weeks', Duration(days: 14)),
  month('Month', Duration(days: 30)),
  all('All', Duration(days: 180));

  const StressRange(this.label, this.duration);
  final String label;
  final Duration duration;
}

/// The "Over time" view: range switch, line chart with visit days, the
/// visit-day insight, the last check and the two actions.
class StressOverTime extends StatefulWidget {
  const StressOverTime({
    super.key,
    required this.checks,
    required this.visits,
    this.showHistoryLink = true,
  });

  /// Newest first.
  final List<StressCheck> checks;
  final List<VisitRecord> visits;
  final bool showHistoryLink;

  @override
  State<StressOverTime> createState() => _StressOverTimeState();
}

class _StressOverTimeState extends State<StressOverTime> {
  StressRange _range = StressRange.twoWeeks;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final points = stressPoints(widget.checks, widget.visits);
    final visitDays = visitDaysOf(widget.visits);
    final gap = visitDayGap(widget.checks, visitDays);
    final last = widget.checks.isEmpty ? null : widget.checks.first;
    final from = DateTime.now().subtract(_range.duration);
    final shownCount = points.where((p) => !p.at.isBefore(from)).length;

    final String insight;
    if (gap != null && gap >= 1) {
      insight =
          'On visit days your stress was ${gap.round()} '
          '${gap.round() == 1 ? 'point' : 'points'} lower.';
    } else if (gap != null && gap <= -1) {
      insight =
          'On visit days your stress was ${(-gap).round()} '
          '${(-gap).round() == 1 ? 'point' : 'points'} higher.';
    } else if (gap != null) {
      insight = 'On visit days your stress was about the same.';
    } else {
      insight =
          'Check on a few visit days and other days to see if nature '
          'helps you.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<StressRange>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            for (final r in StressRange.values)
              ButtonSegment(value: r, label: Text(r.label)),
          ],
          selected: {_range},
          onSelectionChanged: (s) => setState(() => _range = s.first),
        ),
        const SizedBox(height: 12),
        StressLineChart(
          points: points,
          visitDays: visitDays,
          range: _range.duration,
        ),
        if (shownCount < 2)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              shownCount == 0
                  ? 'No scores in this period yet.'
                  : 'One score so far. Check again tomorrow to see your line.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
            ),
          ),
        const SizedBox(height: 6),
        const StressChartLegend(),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: eco.accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.park_outlined, color: eco.accent, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  insight,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: eco.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (last != null) ...[
          const SizedBox(height: 10),
          Text(
            'Last check: ${last.total} · '
            '${StressLevel.of(last.total).label}, '
            '${formatShortDate(last.at)} at ${formatTime(last.at)}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
        ],
        const SizedBox(height: 12),
        // Stacked, so the EcoWell AI chat head (bottom right) never
        // covers "See history".
        FilledButton.icon(
          onPressed: () => context.push('/stress-check'),
          icon: const Icon(Icons.favorite_outline, size: 18),
          label: const Text('Check my stress'),
        ),
        if (widget.showHistoryLink)
          Center(
            child: TextButton(
              onPressed: () => context.push('/stress-history'),
              child: const Text('See history ›'),
            ),
          ),
      ],
    );
  }
}

/// Dashboard card "Your stress": By visit (the old bar chart, passed in)
/// or Over time. Over time is the default once there are checks.
class YourStressCard extends StatefulWidget {
  const YourStressCard({
    super.key,
    required this.checks,
    required this.visits,
    required this.byVisit,
  });

  final List<StressCheck> checks;
  final List<VisitRecord> visits;
  final Widget byVisit;

  @override
  State<YourStressCard> createState() => _YourStressCardState();
}

class _YourStressCardState extends State<YourStressCard> {
  bool? _overTime;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final overTime = _overTime ?? widget.checks.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Text(
            'Your stress',
            style: TextStyle(
              fontFamily: 'serif',
              fontSize: 20,
              color: eco.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('By visit')),
            ButtonSegment(value: true, label: Text('Over time')),
          ],
          selected: {overTime},
          onSelectionChanged: (s) => setState(() => _overTime = s.first),
        ),
        const SizedBox(height: 14),
        if (!overTime)
          widget.byVisit
        else if (widget.checks.isEmpty && widget.visits.isEmpty)
          _Empty(eco: eco)
        else
          StressOverTime(checks: widget.checks, visits: widget.visits),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.eco});

  final EcoColors eco;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(Icons.show_chart, size: 40, color: eco.textTertiary),
        const SizedBox(height: 8),
        Text(
          'See how stressed you are on any day, not just on visits.',
          textAlign: TextAlign.center,
          style: TextStyle(color: eco.textSecondary),
        ),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(180, 44)),
          onPressed: () => context.push('/stress-check'),
          child: const Text('Check my stress'),
        ),
      ],
    );
  }
}
