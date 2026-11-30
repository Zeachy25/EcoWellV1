import 'package:ecowell/core/theme.dart';
import 'package:ecowell/core/theme/eco_colors.dart';
import 'package:ecowell/core/theme/status_bar.dart';
import 'package:ecowell/core/theme/theme_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ThemeModeStorage', () {
    test('defaults to system when nothing is saved', () async {
      expect(await ThemeModeStorage.load(), ThemeMode.system);
    });

    test('unknown values fall back to system', () {
      expect(ThemeModeStorage.parse('sepia'), ThemeMode.system);
      expect(ThemeModeStorage.parse(null), ThemeMode.system);
    });

    test('saves and loads each mode', () async {
      for (final mode in ThemeMode.values) {
        await ThemeModeStorage.save(mode);
        expect(await ThemeModeStorage.load(), mode);
      }
    });
  });

  group('themeModeProvider', () {
    test('starts from the value loaded at startup', () {
      final container = ProviderContainer(
        overrides: [initialThemeModeProvider.overrideWithValue(ThemeMode.dark)],
      );
      addTearDown(container.dispose);
      expect(container.read(themeModeProvider), ThemeMode.dark);
    });

    test('set() applies the mode and persists it', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(themeModeProvider), ThemeMode.system);

      await container.read(themeModeProvider.notifier).set(ThemeMode.light);

      expect(container.read(themeModeProvider), ThemeMode.light);
      // A new start (simulated restart) reads the saved choice.
      expect(await ThemeModeStorage.load(), ThemeMode.light);
    });
  });

  group('statusBarStyle', () {
    test('light icons on dark backgrounds, dark icons on light', () {
      final onDark = statusBarStyle(darkBackground: true);
      final onLight = statusBarStyle(darkBackground: false);
      expect(onDark.statusBarIconBrightness, Brightness.light);
      expect(onDark.statusBarBrightness, Brightness.dark);
      expect(onLight.statusBarIconBrightness, Brightness.dark);
      expect(onLight.statusBarBrightness, Brightness.light);
      // Leaves the navigation bar alone (no forced black bar).
      expect(onDark.systemNavigationBarColor, isNull);
    });
  });

  group('themes', () {
    test('accent is the brand green in light and mint in dark', () {
      expect(EcoColors.light.accent, const Color(0xFF227B4E));
      expect(EcoColors.dark.accent, const Color(0xFF38B289));
    });

    test('light and dark carry the matching EcoColors', () {
      final light = buildLightTheme();
      final dark = buildDarkTheme();
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.extension<EcoColors>(), EcoColors.light);
      expect(dark.extension<EcoColors>(), EcoColors.dark);
      expect(dark.scaffoldBackgroundColor, EcoColors.dark.background);
    });

    testWidgets('context.eco follows the active theme mode', (tester) async {
      late EcoColors seen;
      Widget app(ThemeMode mode) => MaterialApp(
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        themeMode: mode,
        home: Builder(
          builder: (context) {
            seen = context.eco;
            return const SizedBox();
          },
        ),
      );

      await tester.pumpWidget(app(ThemeMode.light));
      expect(seen.surface, EcoColors.light.surface);

      await tester.pumpWidget(app(ThemeMode.dark));
      await tester.pumpAndSettle(); // let the theme animation finish
      expect(seen.surface, EcoColors.dark.surface);
    });
  });
}
