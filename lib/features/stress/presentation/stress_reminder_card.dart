import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/glass.dart';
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
    this.glass = false,
  });

  /// False while the visits have not loaded, so a visit day never flashes
  /// the card.
  final bool ready;
  final DateTime? lastVisit;
  final EdgeInsets padding;

  /// Liquid Glass look for the dark Home: frosted card, mint glow and a
  /// solid mint Check button.
  final bool glass;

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
    final glass = widget.glass;
    final g = context.glass;
    final accent = glass ? g.accent : eco.accent;
    return Padding(
      padding: widget.padding.copyWith(
        bottom: widget.padding.bottom + Responsive.size(context, 12),
      ),
      child: Material(
        color: glass ? g.fill : eco.surface,
        borderRadius: BorderRadius.circular(glass ? 22 : 18),
        shadowColor: g.shadow?.color,
        elevation: glass && g.shadow != null ? 4 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(glass ? 22 : 18),
          onTap: () => context.push('/stress-check'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(glass ? 22 : 18),
              border: Border.all(
                color: glass ? g.border : eco.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: glass ? 46 : 44,
                  height: glass ? 46 : 44,
                  decoration: BoxDecoration(
                    color: glass
                        ? g.accentSoft
                        : accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: glass
                        ? Border.all(color: accent.withValues(alpha: 0.35))
                        : null,
                    boxShadow: glass && g.isDark
                        ? [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.25),
                              blurRadius: 18,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(Icons.favorite_outline, color: accent),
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
                          fontWeight: glass ? FontWeight.w700 : FontWeight.w800,
                          color: glass ? g.text : eco.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '4 quick questions, about 1 minute',
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 12.5),
                          color: glass
                              ? g.textSecondary
                              : eco.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (glass)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 38),
                      backgroundColor: g.accent,
                      foregroundColor: g.onAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      textStyle: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: () => context.push('/stress-check'),
                    child: const Text('Check'),
                  )
                else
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
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: glass ? g.textTertiary : eco.textTertiary,
                  ),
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
