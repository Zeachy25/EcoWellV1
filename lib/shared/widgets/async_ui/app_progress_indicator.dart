import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';

class AppProgressIndicator extends StatelessWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final double? value;
  final String? semanticLabel;

  const AppProgressIndicator({
    super.key,
    this.size = 20,
    this.strokeWidth = 2,
    this.color,
    this.value,
    this.semanticLabel,
  });

  const AppProgressIndicator.button({
    super.key,
    this.size = 18,
    this.strokeWidth = 2,
    this.color = Colors.white,
    this.value,
    this.semanticLabel,
  });

  const AppProgressIndicator.inline({
    super.key,
    this.size = 18,
    this.strokeWidth = 2,
    this.color,
    this.value,
    this.semanticLabel,
  });

  const AppProgressIndicator.section({
    super.key,
    this.size = 28,
    this.strokeWidth = 2.5,
    this.color,
    this.value,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final indicator = CircularProgressIndicator(
      value: value,
      color: color ?? Theme.of(context).colorScheme.primary,
      strokeWidth: strokeWidth,
    );

    return Semantics(
      label: semanticLabel ?? 'Loading',
      child: SizedBox(width: size, height: size, child: indicator),
    );
  }
}

class AppLoadingFooter extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const AppLoadingFooter({super.key, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: const Center(child: AppProgressIndicator.inline()),
    );
  }
}

class AppLinearProgress extends StatelessWidget {
  final double? value;
  final Color color;
  /// Null means the theme's mintLight.
  final Color? backgroundColor;
  final double minHeight;
  final BorderRadius? borderRadius;

  const AppLinearProgress({
    super.key,
    this.value,
    this.color = AppColors.primaryGreen,
    this.backgroundColor,
    this.minHeight = 7,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return LinearProgressIndicator(
      value: value,
      minHeight: minHeight,
      color: color,
      backgroundColor: backgroundColor ?? context.eco.mintLight,
      borderRadius: borderRadius ?? BorderRadius.circular(10),
    );
  }
}
