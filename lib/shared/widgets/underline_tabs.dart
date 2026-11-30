import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/eco_colors.dart';
import '../../core/utils/responsive.dart';

/// One tab of [UnderlineTabs].
class UnderlineTab {
  const UnderlineTab(this.label, {this.icon});

  final String label;
  final IconData? icon;
}

/// A row of tabs with a green underline under the chosen one, on a surface
/// with a hairline below. Explore uses it for For you / Following, a
/// profile for Posts / Photos. With [expand] the tabs share the width
/// evenly; otherwise they sit at the start, 24 px apart.
class UnderlineTabs extends StatelessWidget {
  const UnderlineTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  final List<UnderlineTab> tabs;
  final int selected;
  final ValueChanged<int> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;

    Widget tab(int i) {
      final t = tabs[i];
      final isSelected = i == selected;
      final color = isSelected ? eco.textPrimary : eco.textSecondary;
      return Semantics(
        selected: isSelected,
        button: true,
        child: InkWell(
          onTap: () => onChanged(i),
          child: Container(
            height: 48,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 3,
                  color: isSelected
                      ? AppColors.primaryGreen
                      : Colors.transparent,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (t.icon != null) ...[
                  Icon(t.icon, size: 20, color: color),
                  const SizedBox(width: 8),
                ],
                Text(
                  t.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: eco.surface,
        border: Border(bottom: BorderSide(color: eco.cardBorder)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: expand ? 0 : Responsive.horizontalPadding(context),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            if (expand)
              Expanded(child: tab(i))
            else ...[
              if (i > 0) const SizedBox(width: 24),
              tab(i),
            ],
        ],
      ),
    );
  }
}
