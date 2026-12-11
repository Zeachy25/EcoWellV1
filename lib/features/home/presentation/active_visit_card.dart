import 'package:flutter/material.dart';

import '../../../shared/widgets/glass.dart';

/// Home's card for the place the user is at, in the same glass style as
/// "Nearest green space" (it takes that card's spot).
///
/// - [inProgress]: the arrival questions were submitted and the visit is
///   running. Tap: back to the visit screen (exercises, timer, End visit).
/// - Otherwise the user is inside the place but has not checked in (Maybe
///   later, LATER on the notification, Back on the questions, or a cancelled
///   visit). Tap: the 4 arrival questions.
class ActiveVisitCard extends StatelessWidget {
  const ActiveVisitCard({
    super.key,
    required this.placeName,
    required this.inProgress,
    required this.onTap,
  });

  final String placeName;
  final bool inProgress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final label = inProgress ? 'VISIT IN PROGRESS' : "YOU'RE HERE";
    final hint = inProgress
        ? 'Tap to go back to your visit'
        : 'Check in when you are ready';
    return GlassPanel(
      blur: true,
      onTap: onTap,
      semanticLabel: '$label: $placeName. $hint',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w800,
                    color: g.accent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  placeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: g.text,
                  ),
                ),
                Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: g.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(shape: BoxShape.circle, color: g.accent),
            child: Icon(Icons.arrow_forward, color: g.onAccent),
          ),
        ],
      ),
    );
  }
}
