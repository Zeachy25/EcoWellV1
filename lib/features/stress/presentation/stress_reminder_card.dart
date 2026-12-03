import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../data/stress_reminder.dart';
import '../data/stress_repository.dart';

/// Home card "How's your stress today?". Hidden after a check today, on
/// visit days, or after × (see [StressReminder] for the easing rule).
class StressReminderCard extends ConsumerStatefulWidget {
  const StressReminderCard({
    super.key,
    required this.ready,
    required this.lastVisit,
    this.padding = EdgeInsets.zero,
  });

  /// False while the visits have not loaded, so a visit day never flashes
  /// the card.
  final bool ready;
  final DateTime? lastVisit;
  final EdgeInsets padding;

  @override
  ConsumerState<StressReminderCard> createState() => _StressReminderCardState();
}

class _StressReminderCardState extends ConsumerState<StressReminderCard> {
  bool _show = false;
  bool _hiddenNow = false;
  String? _askedFor;

  void _evaluate(DateTime? latestCheck) {
    final now = DateTime.now();
    final key =
        '${widget.lastVisit?.millisecondsSinceEpoch}|'
        '${latestCheck?.millisecondsSinceEpoch}|'
        '${now.year}-${now.month}-${now.day}';
    if (key == _askedFor) return;
    _askedFor = key;
    StressReminder.shouldShow(
      lastVisit: widget.lastVisit,
      latestCheck: latestCheck,
    ).then((show) {
      if (mounted && show != _show) setState(() => _show = show);
    });
  }

  Future<void> _dismiss() async {
    setState(() => _hiddenNow = true);
    await StressReminder.dismissed();
  }

  @override
  Widget build(BuildContext context) {
    final checks = ref.watch(stressChecksProvider);
    if (widget.ready && checks.hasValue) {
      final list = checks.value!;
      _evaluate(list.isEmpty ? null : list.first.at);
    }
    if (!_show || _hiddenNow || !widget.ready || !checks.hasValue) {
      return const SizedBox.shrink();
    }

    final eco = context.eco;
    return Padding(
      padding: widget.padding.copyWith(
        bottom: widget.padding.bottom + Responsive.size(context, 12),
      ),
      child: Material(
        color: eco.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.push('/stress-check'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: eco.cardBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: eco.accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.favorite_outline, color: eco.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "How's your stress today?",
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 15),
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '4 quick questions, about 1 minute',
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 12.5),
                          color: eco.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 40),
                  ),
                  onPressed: () => context.push('/stress-check'),
                  child: const Text('Check'),
                ),
                IconButton(
                  tooltip: 'Not today',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 18, color: eco.textTertiary),
                  onPressed: _dismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
