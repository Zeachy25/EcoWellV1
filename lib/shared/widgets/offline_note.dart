import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/eco_colors.dart';

/// Orange note at the top of a screen that is showing its last saved copy
/// while the phone is offline (Explore feed, a profile).
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key, required this.message, this.margin});

  final String message;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.eco.orangeLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.streakOrange.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, size: 18, color: AppColors.streakOrange),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: context.eco.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
