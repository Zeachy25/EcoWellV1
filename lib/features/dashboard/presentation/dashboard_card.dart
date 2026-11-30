import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';

/// The white, softly shadowed card used across the dashboard.
/// The child supplies its own padding.
class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.child,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: context.eco.cardShadow,
      ),
      child: child,
    );
  }
}