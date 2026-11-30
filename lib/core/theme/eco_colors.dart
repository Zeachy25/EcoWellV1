import 'package:flutter/material.dart';

/// The palette colours that change between light and dark mode.
///
/// Brand and accent colours that work on both (primaryGreen, mintGreen,
/// streakOrange, score colours, gradients, textOnDark) stay as constants in
/// `AppColors`. Everything that is a page, card, border, tint or text colour
/// lives here, so a widget that reads `context.eco.surface` follows the
/// current theme automatically.
///
/// Registered on both themes in `core/theme.dart`; read it with
/// `context.eco` (see [EcoColorsContext]). To add a colour: add the field,
/// a light and a dark value, and a line in [copyWith] and [lerp].
@immutable
class EcoColors extends ThemeExtension<EcoColors> {
  const EcoColors({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.cardBorder,
    required this.inputFill,
    required this.inputBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.greenInk,
    required this.greenInkSoft,
    required this.accent,
    required this.mintLight,
    required this.mintSoft,
    required this.orangeLight,
    required this.infoLight,
    required this.infoText,
    required this.errorLight,
    required this.errorText,
    required this.warningText,
    required this.pinkLight,
    required this.shadowColor,
  });

  /// The original EcoWell light palette (from the mockups).
  static const light = EcoColors(
    background: Color(0xFFF7FAF7), // calm green-tinted white
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF1F5F1),
    cardBorder: Color(0xFFE5EDE5),
    inputFill: Color(0xFFFAFDFB),
    inputBorder: Color(0xFF90D5B7),
    textPrimary: Color(0xFF112217),
    textSecondary: Color(0xFF55695C),
    textTertiary: Color(0xFF889C8E),
    greenInk: Color(0xFF143D2B), // = AppColors.forestDark
    greenInkSoft: Color(0xFF1B4D36), // = AppColors.forestMid
    accent: Color(0xFF227B4E), // = AppColors.primaryGreen
    mintLight: Color(0xFFE8F5EE),
    mintSoft: Color(0xFFC7EBD9),
    orangeLight: Color(0xFFFFF3E8),
    infoLight: Color(0xFFEDF3FC),
    infoText: Color(0xFF1F4E79),
    errorLight: Color(0xFFFDEEEE),
    errorText: Color(0xFFB42318),
    warningText: Color(0xFF9A4A10),
    pinkLight: Color(0xFFFFE9EC),
    shadowColor: Color(0x0F000000), // black at 6%
  );

  /// Deep forest greens instead of pure black, to keep the calm feel.
  static const dark = EcoColors(
    background: Color(0xFF0F1A14),
    surface: Color(0xFF17251D),
    surfaceMuted: Color(0xFF1E2E25),
    cardBorder: Color(0xFF2A3D32),
    inputFill: Color(0xFF1A2920),
    inputBorder: Color(0xFF3F7A5E),
    textPrimary: Color(0xFFE6F0E9),
    textSecondary: Color(0xFFA9BCB0),
    textTertiary: Color(0xFF7C8F83),
    greenInk: Color(0xFFBFE6D0),
    greenInkSoft: Color(0xFF9AD4B6),
    accent: Color(0xFF38B289), // = AppColors.mintGreen: readable on dark
    mintLight: Color(0xFF1E3A2C),
    mintSoft: Color(0xFF2E5A44),
    orangeLight: Color(0xFF3A2A1C),
    infoLight: Color(0xFF1A2636),
    infoText: Color(0xFFA8CBF0),
    errorLight: Color(0xFF3A1E1E),
    errorText: Color(0xFFFFA39B),
    warningText: Color(0xFFFFB98A),
    pinkLight: Color(0xFF3A2328),
    shadowColor: Color(0x4D000000), // black at 30%: a faint one would not show
  );

  final Color background;
  final Color surface;
  final Color surfaceMuted;
  final Color cardBorder;
  final Color inputFill;
  final Color inputBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// Deep-green headings and icons on surfaces (forest green in light mode).
  final Color greenInk;
  final Color greenInkSoft;

  /// Green text and icons on surfaces (links, place pins, highlights).
  /// Filled green buttons keep `AppColors.primaryGreen` with white text.
  final Color accent;

  final Color mintLight;
  final Color mintSoft;
  final Color orangeLight;

  /// Blue info tint and the text that sits on it.
  final Color infoLight;
  final Color infoText;

  /// Red error tint and the text that sits on it.
  final Color errorLight;
  final Color errorText;

  /// Text on [orangeLight] warnings.
  final Color warningText;

  /// Soft pink circle behind the lungs icon.
  final Color pinkLight;

  /// Shadow colour including its opacity.
  final Color shadowColor;

  /// Card shadow for either mode. In dark mode pair it with a [cardBorder]
  /// outline, since shadows show little on dark backgrounds.
  List<BoxShadow> get cardShadow => [
    BoxShadow(color: shadowColor, blurRadius: 10, offset: const Offset(0, 4)),
  ];

  @override
  EcoColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceMuted,
    Color? cardBorder,
    Color? inputFill,
    Color? inputBorder,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? greenInk,
    Color? greenInkSoft,
    Color? accent,
    Color? mintLight,
    Color? mintSoft,
    Color? orangeLight,
    Color? infoLight,
    Color? infoText,
    Color? errorLight,
    Color? errorText,
    Color? warningText,
    Color? pinkLight,
    Color? shadowColor,
  }) => EcoColors(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceMuted: surfaceMuted ?? this.surfaceMuted,
    cardBorder: cardBorder ?? this.cardBorder,
    inputFill: inputFill ?? this.inputFill,
    inputBorder: inputBorder ?? this.inputBorder,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    textTertiary: textTertiary ?? this.textTertiary,
    greenInk: greenInk ?? this.greenInk,
    greenInkSoft: greenInkSoft ?? this.greenInkSoft,
    accent: accent ?? this.accent,
    mintLight: mintLight ?? this.mintLight,
    mintSoft: mintSoft ?? this.mintSoft,
    orangeLight: orangeLight ?? this.orangeLight,
    infoLight: infoLight ?? this.infoLight,
    infoText: infoText ?? this.infoText,
    errorLight: errorLight ?? this.errorLight,
    errorText: errorText ?? this.errorText,
    warningText: warningText ?? this.warningText,
    pinkLight: pinkLight ?? this.pinkLight,
    shadowColor: shadowColor ?? this.shadowColor,
  );

  @override
  EcoColors lerp(EcoColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return EcoColors(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      cardBorder: l(cardBorder, other.cardBorder),
      inputFill: l(inputFill, other.inputFill),
      inputBorder: l(inputBorder, other.inputBorder),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      greenInk: l(greenInk, other.greenInk),
      greenInkSoft: l(greenInkSoft, other.greenInkSoft),
      accent: l(accent, other.accent),
      mintLight: l(mintLight, other.mintLight),
      mintSoft: l(mintSoft, other.mintSoft),
      orangeLight: l(orangeLight, other.orangeLight),
      infoLight: l(infoLight, other.infoLight),
      infoText: l(infoText, other.infoText),
      errorLight: l(errorLight, other.errorLight),
      errorText: l(errorText, other.errorText),
      warningText: l(warningText, other.warningText),
      pinkLight: l(pinkLight, other.pinkLight),
      shadowColor: l(shadowColor, other.shadowColor),
    );
  }
}

extension EcoColorsContext on BuildContext {
  /// The theme-aware EcoWell palette. Falls back to the light palette if a
  /// theme without the extension is in use (for example a bare test app).
  EcoColors get eco => Theme.of(this).extension<EcoColors>() ?? EcoColors.light;

  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}
