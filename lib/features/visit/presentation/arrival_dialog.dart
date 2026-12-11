import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../map/domain/green_space.dart';

/// The pop-up when EcoWell is open and the user walks into a green space:
/// "You made it to ...!" with Check in and Maybe later. Looks like the
/// arrival card in Directions.
///
/// Returns true for Check in. Maybe later, Back and a tap outside return
/// false.
Future<bool> showArrivalDialog(BuildContext context, GreenSpace space) async {
  final checkIn = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    builder: (_) => ArrivalDialog(placeName: space.name),
  );
  return checkIn ?? false;
}

class ArrivalDialog extends StatelessWidget {
  const ArrivalDialog({super.key, required this.placeName});

  final String placeName;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 36),
            padding: const EdgeInsets.fromLTRB(22, 50, 22, 12),
            decoration: BoxDecoration(
              color: eco.surface,
              borderRadius: BorderRadius.circular(28),
              border: context.isDarkMode
                  ? Border.all(color: eco.cardBorder)
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "YOU'RE HERE",
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: context.isDarkMode
                        ? const Color(0xFF3DD68C)
                        : AppColors.primaryGreen,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'You made it to $placeName!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: eco.greenInk,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  "Before you explore, let's check in. 4 quick questions "
                  'about how you have been feeling.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.45,
                    color: eco.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('Check in'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('Maybe later'),
                ),
              ],
            ),
          ),
          // Leaf badge, as on the Directions arrival card.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: reduceMotion ? 1 : 0.4, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutBack,
            builder: (_, s, child) => Transform.scale(scale: s, child: child),
            child: ExcludeSemantics(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.isDarkMode
                      ? const Color(0xFF3DD68C)
                      : const Color(0xFF22A06B),
                  border: Border.all(color: eco.surface, width: 5),
                ),
                child: const Icon(Icons.eco, color: Colors.white, size: 32),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
