part of 'streak_popup.dart';

// The week row, the bottom card and the milestone bar of the streak popup.

/// Circular day indicator for Monday through Sunday.
class _DayIndicator extends StatelessWidget {
  const _DayIndicator({
    required this.label,
    required this.isVisited,
    required this.isToday,
  });

  final String label;
  final bool isVisited;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final double circleSize = Responsive.size(context, 32).clamp(24.0, 36.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: circleSize,
          height: circleSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isVisited
                ? const Color(0xFF2E9E6B)
                : (isToday ? context.eco.mintLight : context.eco.surfaceMuted),
            border: Border.all(
              color: isVisited
                  ? const Color(0xFF237E55)
                  : (isToday
                        ? const Color(0xFF38B289)
                        : context.eco.inputBorder),
              width: isToday ? 2.0 : 1.4,
            ),
            boxShadow: isVisited
                ? [
                    BoxShadow(
                      color: const Color(0xFF2E9E6B).withValues(alpha: 0.35),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: isVisited
                ? Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: Responsive.size(context, 18).clamp(14.0, 20.0),
                  )
                : (isToday
                      ? Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF38B289),
                          ),
                        )
                      : null),
          ),
        ),
        SizedBox(height: Responsive.size(context, 6).clamp(3.0, 6.0)),
        Text(
          label,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 12),
            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
            color: isToday ? context.eco.textPrimary : context.eco.textSecondary,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Cards
// ─────────────────────────────────────────────────────────────────────────────

const _milestones = [3, 7, 14, 30, 60, 100];

String _milestoneLabel(int days) {
  if (days == 7) return '1 week';
  if (days == 14) return '2 weeks';
  return '$days days';
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: context.eco.surface,
  borderRadius: BorderRadius.circular(
    Responsive.radius(context, 24).clamp(16.0, 24.0),
  ),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.28),
      blurRadius: Responsive.size(context, 24).clamp(12.0, 24.0),
      offset: Offset(0, Responsive.size(context, 10).clamp(5.0, 10.0)),
    ),
  ],
);

EdgeInsets _cardPadding(BuildContext context) => EdgeInsets.symmetric(
  horizontal: Responsive.size(context, 12).clamp(10.0, 16.0),
  vertical: Responsive.size(context, 16).clamp(12.0, 18.0),
);

/// Mon-Sun row shared by both cards.
class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.visited});

  final Set<int> visited;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final todayWeekday = DateTime.now().weekday;
    return Row(
      children: [
        for (var i = 1; i <= 7; i++)
          Expanded(
            child: _DayIndicator(
              label: _days[i - 1],
              isVisited: visited.contains(i),
              isToday: i == todayWeekday,
            ),
          ),
      ],
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 1,
      color: context.eco.cardBorder,
    );
  }
}

/// Week tracker, message, and a progress bar to the next milestone.
class _StreakBottomCard extends StatelessWidget {
  const _StreakBottomCard({
    required this.visited,
    required this.title,
    required this.subtitle,
    required this.streakDays,
  });

  final Set<int> visited;
  final String title;
  final String subtitle;
  final int streakDays;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: _cardPadding(context),
      decoration: _cardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WeekRow(visited: visited),
          SizedBox(height: Responsive.size(context, 14).clamp(10.0, 14.0)),
          const _CardDivider(),
          SizedBox(height: Responsive.size(context, 14).clamp(8.0, 14.0)),
          Text(
            title,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 17),
              fontWeight: FontWeight.w800,
              color: AppColors.streakOrange,
              letterSpacing: 0.2,
            ),
          ),
          SizedBox(height: Responsive.size(context, 4)),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 13),
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: context.eco.textSecondary,
            ),
          ),
          _MilestoneBar(days: streakDays),
        ],
      ),
    );
  }
}

/// "Next: 1 week . 3 days to go" with a bar that fills when the popup opens.
class _MilestoneBar extends StatelessWidget {
  const _MilestoneBar({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final next = _milestones.where((m) => m > days).firstOrNull;
    if (next == null) return const SizedBox.shrink();
    final prev = _milestones
        .where((m) => m <= days)
        .fold<int>(0, (a, b) => b > a ? b : a);
    final progress = ((days - prev) / (next - prev)).clamp(0.0, 1.0);
    final toGo = next - days;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Padding(
      padding: EdgeInsets.only(top: Responsive.size(context, 16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Next: ${_milestoneLabel(next)}',
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 12.5),
                  fontWeight: FontWeight.w700,
                  color: context.eco.textPrimary,
                ),
              ),
              Text(
                '$toGo ${toGo == 1 ? 'day' : 'days'} to go',
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 12),
                  color: context.eco.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 8,
                backgroundColor: AppColors.streakOrange.withValues(alpha: 0.16),
                valueColor: const AlwaysStoppedAnimation(
                  AppColors.streakOrange,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Start your streak popup (no streak yet)
// ─────────────────────────────────────────────────────────────────────────────
