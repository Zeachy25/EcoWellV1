import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../dashboard/domain/dashboard_models.dart';

part 'streak_flame.dart';
part 'streak_week.dart';
part 'streak_start_lost_popups.dart';
part 'streak_celebration.dart';

/// Encouraging lines shown under the streak count. One is picked at random
/// each time the dialog opens if a generic message is needed.
const _messages = [
  'Nice work! Let\u2019s make it count tomorrow.',
  'You\u2019re building a great habit.',
  'One more day stronger.',
  'Nature is doing its thing.',
  'Consistency looks good on you.',
  'Keep the fire alive.',
  'Your streak is glowing.',
  'See you tomorrow?',
];

/// Shows the celebration dialog when the daily streak increased after a
/// finished visit. Call this after the result screen is already visible.
///
/// It can also be opened from Home for a streak that is still alive. In that
/// case pass [visitedToday] = false (today is not ticked, there is no confetti
/// and the title changes) and an optional [timeLeft] such as "5 h 20 min" for
/// the countdown line.
Future<void> showStreakPopup(
  BuildContext context,
  int streakCount, {
  bool visitedToday = true,
  String? timeLeft,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Daily Streak',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) => StreakPopup(
      streakCount: streakCount,
      visitedToday: visitedToday,
      timeLeft: timeLeft,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
      );
      return ScaleTransition(
        scale: curved,
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}

/// Shows the "start your streak" popup for a user with no streak yet. It uses
/// the bright celebration look (live flame, colorful confetti) because
/// starting something new is good news, unlike the calm "streak ended" popup.
Future<void> showStreakStartPopup(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Start your streak',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) =>
        const StreakStartPopup(),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
      );
      return ScaleTransition(
        scale: curved,
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}

/// Shows the "streak ended" popup. It matches the celebration popup in layout
/// but is calmer: no confetti, no bounce, and the flame goes out as it opens.
///
///  * [ended] true  -> a streak was lost. [lostStreak] is how long it was
///    (0 if unknown), [longest] is the user's best, [lastVisit] the last visit.
///  * [ended] false -> the user has never had a streak; it invites them to
///    start one.
Future<void> showStreakLostPopup(
  BuildContext context, {
  bool ended = true,
  int lostStreak = 0,
  int longest = 0,
  DateTime? lastVisit,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Streak ended',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (context, animation, secondaryAnimation) => StreakLostPopup(
      ended: ended,
      lostStreak: lostStreak,
      longest: longest,
      lastVisit: lastVisit,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.04),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The streak popup's one-time confetti burst, for other screens (the visit
/// completion screen). Nothing is drawn when reduced motion is on.
class StreakConfetti extends StatelessWidget {
  const StreakConfetti({super.key});

  @override
  Widget build(BuildContext context) =>
      const IgnorePointer(child: _ConfettiBurst());
}

/// The streak popup's Mon–Sun row with this week's visits ticked, today
/// included (it is shown right after a visit).
class StreakWeekRow extends ConsumerWidget {
  const StreakWeekRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(dashboardProvider);
    return _WeekRow(
      visited: _weekVisited(
        dash.hasValue ? dash.value : null,
        includeToday: true,
      ),
    );
  }
}

/// Mon (1) through Sun (7) of the current calendar week that have a visit.
Set<int> _weekVisited(DashboardData? dash, {required bool includeToday}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monday = today.subtract(Duration(days: now.weekday - 1));
  final visited = <int>{if (includeToday) now.weekday};
  if (dash == null) return visited;
  for (final v in dash.recent) {
    final d = v.entryTime.toLocal();
    final day = DateTime(d.year, d.month, d.day);
    final diff = day.difference(monday).inDays;
    if (diff >= 0 && diff < 7) visited.add(diff + 1);
  }
  return visited;
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared frame
// ─────────────────────────────────────────────────────────────────────────────

/// Night-time frame for both popups: blurred app behind a deep green scrim
/// (so the flame is the brightest thing on screen), close button, and a
/// centered column. Tapping outside the content closes the popup.
class _PopupShell extends StatelessWidget {
  const _PopupShell({
    required this.children,
    this.confetti = false,
    this.vividConfetti = false,
  });

  final List<Widget> children;
  final bool confetti;

  /// More colors and more pieces, for the "start your streak" popup.
  final bool vividConfetti;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -0.35),
                    radius: 1.1,
                    colors: [Color(0xCC1B4D36), Color(0xF2092017)],
                  ),
                ),
              ),
            ),
            if (confetti)
              IgnorePointer(child: _ConfettiBurst(vivid: vividConfetti)),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: Responsive.horizontalPadding(context),
                    vertical: Responsive.size(context, 12),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.28),
                                ),
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: Responsive.size(context, 4)),
                        ...children,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Party poppers sit in front, so their confetti flies across the
            // card instead of hiding behind it.
            if (confetti) const IgnorePointer(child: _PartyPoppers()),
          ],
        ),
      ),
    );
  }
}

/// Taps inside the card shouldn't dismiss the popup.
class _Absorb extends StatelessWidget {
  const _Absorb({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: child,
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: Responsive.size(context, 50).clamp(44.0, 54.0),
      child: ElevatedButton(
        onPressed: () => Navigator.of(context).pop(),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 4,
          shadowColor: color.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Responsive.radius(context, 16)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 15),
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Celebration popup (streak is alive)
// ─────────────────────────────────────────────────────────────────────────────

class StreakPopup extends ConsumerStatefulWidget {
  const StreakPopup({
    super.key,
    required this.streakCount,
    this.visitedToday = true,
    this.timeLeft,
  });

  /// Total consecutive days, straight from the visit result.
  final int streakCount;

  /// False when opened from Home before today's visit.
  final bool visitedToday;

  /// Time left to keep the streak, e.g. "5 h 20 min". Optional.
  final String? timeLeft;

  @override
  ConsumerState<StreakPopup> createState() => _StreakPopupState();
}

class _StreakPopupState extends ConsumerState<StreakPopup> {
  late final String _message = _messages[Random().nextInt(_messages.length)];

  /// Days below a week stay in days; a full week or more is shown as weeks.
  bool get _inWeeks => widget.streakCount >= 7;

  /// The big number matches the unit: weeks once there is a full week.
  int get _number => _inWeeks ? widget.streakCount ~/ 7 : widget.streakCount;

  String get _unitLabel => _inWeeks ? 'week streak' : 'day streak';

  String? get _detail =>
      _inWeeks ? '${widget.streakCount} days in a row' : null;

  String get _subtitleText {
    if (!widget.visitedToday) {
      return widget.timeLeft == null
          ? 'Visit a green space today to keep it going'
          : 'Visit a green space within ${widget.timeLeft} to keep it going';
    }
    if (_inWeeks) return _message;
    return 'Let\u2019s make it Day ${widget.streakCount + 1} tomorrow';
  }

  @override
  Widget build(BuildContext context) {
    final dash = ref.watch(dashboardProvider);
    final visited = _weekVisited(
      dash.hasValue ? dash.value : null,
      includeToday: widget.visitedToday,
    );

    return _PopupShell(
      confetti: widget.visitedToday,
      children: [
        _StreakFlameHero(
          number: _number,
          // Just finished a visit: the number rolls up from the day before.
          countFrom: (widget.visitedToday && !_inWeeks && _number >= 1)
              ? _number - 1
              : null,
          unitLabel: _unitLabel,
          detail: _detail,
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _Absorb(
          child: _StreakBottomCard(
            visited: visited,
            title: widget.visitedToday ? 'Nice work!' : 'Keep it going',
            subtitle: _subtitleText,
            streakDays: widget.streakCount,
          ),
        ),
        SizedBox(height: Responsive.size(context, 20)),
        _PrimaryButton(
          label: widget.visitedToday ? 'Awesome, keep going!' : 'Got it',
          color: AppColors.streakOrange,
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Animated flame hero
// ─────────────────────────────────────────────────────────────────────────────
