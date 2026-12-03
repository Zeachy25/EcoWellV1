import 'package:flutter/material.dart';

import 'theme/eco_colors.dart';

/// The single source for both app themes. New widgets should read colours
/// from `Theme.of(context).colorScheme` or `context.eco` (never fixed light
/// colours), so they work in light and dark mode without extra code.
const _seed = Color(0xFF2E7D5B);

ThemeData buildLightTheme() => _buildTheme(
  ColorScheme.fromSeed(seedColor: _seed),
  EcoColors.light,
);

ThemeData buildDarkTheme() => _buildTheme(
  ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark).copyWith(
    surface: EcoColors.dark.surface,
    onSurface: EcoColors.dark.textPrimary,
    onSurfaceVariant: EcoColors.dark.textSecondary,
    outlineVariant: EcoColors.dark.cardBorder,
  ),
  EcoColors.dark,
  scaffoldBackground: EcoColors.dark.background,
);

ThemeData _buildTheme(
  ColorScheme scheme,
  EcoColors eco, {
  Color? scaffoldBackground,
}) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffoldBackground,
    extensions: [eco],
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // Messages float above the bottom bar instead of pushing the + button
    // up (Flutter's default fixed SnackBar moves the docked button).
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}
