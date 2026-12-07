import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Colours of the Liquid Glass screens (Home, Weather outlook) for the
/// current theme. Light, System and Dark in Settings all work: read it
/// with `context.glass`.
///
/// Text and buttons that sit on the nature photo at the top stay white
/// in both themes (the photo is darkened there); everything below uses
/// these colours.
class GlassPalette {
  const GlassPalette._({
    required this.isDark,
    required this.background,
    required this.fill,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.divider,
    required this.chipFill,
    required this.photoAccent,
    this.shadow,
  });

  final bool isDark;

  /// Page background under the photo.
  final Color background;

  /// Frosted panel fill and its thin border.
  final Color fill;
  final Color border;

  final Color text;
  final Color textSecondary;
  final Color textTertiary;

  /// Labels, icons and main buttons; [onAccent] is text on them.
  final Color accent;
  final Color onAccent;

  /// Soft accent background (icon circles, highlighted hour).
  final Color accentSoft;

  /// Thin lines inside panels.
  final Color divider;

  /// Small pills inside panels (heart and share counts).
  final Color chipFill;

  /// Accent for small words on the photo ("Forecast").
  final Color photoAccent;

  /// Soft shadow under panels in the light theme.
  final BoxShadow? shadow;

  static const dark = GlassPalette._(
    isDark: true,
    background: Color(0xFF07140F),
    fill: Color(0x14FFFFFF),
    border: Color(0x24FFFFFF),
    text: Colors.white,
    textSecondary: Color(0xA6FFFFFF),
    textTertiary: Color(0x80FFFFFF),
    accent: Color(0xFF8DE2C8),
    onAccent: Color(0xFF0E3324),
    accentSoft: Color(0x298DE2C8),
    divider: Color(0x14FFFFFF),
    chipFill: Color(0x14FFFFFF),
    photoAccent: Color(0xFF8DE2C8),
  );

  static const light = GlassPalette._(
    isDark: false,
    background: Color(0xFFEEF4F0),
    fill: Color(0xBDFFFFFF),
    border: Color(0xF2FFFFFF),
    text: Color(0xFF143D2B),
    textSecondary: Color(0xFF4F6B5D),
    textTertiary: Color(0xFF7D9489),
    accent: Color(0xFF227B4E),
    onAccent: Colors.white,
    accentSoft: Color(0xFFE7F6EE),
    divider: Color(0xFFE1ECE5),
    chipFill: Color(0xFFEEF4F0),
    photoAccent: Colors.white,
    shadow: BoxShadow(
      color: Color(0x14143D2B),
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  );
}

extension GlassContext on BuildContext {
  /// The Liquid Glass colours for the current theme.
  GlassPalette get glass => Theme.of(this).brightness == Brightness.dark
      ? GlassPalette.dark
      : GlassPalette.light;
}

/// A frosted panel: see-through fill with a thin light border.
///
/// [blur] adds a real background blur. It costs more to draw, so use it
/// only where the panel sits over the photo, not on every list item.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 24,
    this.blur = false,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool blur;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    Widget panel = Material(
      color: g.fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: g.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
    if (blur) {
      panel = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: panel,
        ),
      );
    }
    if (g.shadow != null) {
      panel = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [g.shadow!],
        ),
        child: panel,
      );
    }
    if (semanticLabel != null) {
      panel = Semantics(
        button: onTap != null,
        label: semanticLabel,
        excludeSemantics: true,
        child: panel,
      );
    }
    return panel;
  }
}

/// Round frosted button for the top bar (search, bell, settings, back).
/// On the photo it is white; with [onLight] (the light theme's top bar
/// after scrolling) it is a white circle with dark icons.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.onLight = false,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final bool onLight;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Material(
            color: onLight ? Colors.white : const Color(0x1FFFFFFF),
            shape: CircleBorder(
              side: BorderSide(
                color: onLight
                    ? GlassPalette.light.divider
                    : const Color(0x33FFFFFF),
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(
                width: size,
                height: size,
                child: Center(
                  child: IconTheme(
                    data: IconThemeData(
                      color: onLight ? GlassPalette.light.text : Colors.white,
                      size: 20,
                    ),
                    child: icon,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small frosted chip (Humidity 76%, Wind 3 km/h, …).
class GlassChip extends StatelessWidget {
  const GlassChip({super.key, required this.label, this.icon, this.onTap});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final fill = g.isDark ? const Color(0x2EFFFFFF) : const Color(0xC7FFFFFF);
    final border = g.isDark ? const Color(0x47FFFFFF) : Colors.white;
    final iconColor = g.isDark ? Colors.white : g.accent;
    return Material(
      color: fill,
      shape: StadiumBorder(side: BorderSide(color: border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: iconColor),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: g.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
