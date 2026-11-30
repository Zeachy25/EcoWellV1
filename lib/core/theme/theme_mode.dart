import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logger.dart';

/// Saves the Appearance choice (System / Light / Dark) on the device.
/// Kept on sign-out: it is a device preference, not personal data.
class ThemeModeStorage {
  ThemeModeStorage._();

  static const key = 'appearance.themeMode';

  /// Unknown or missing values mean "follow the system".
  static ThemeMode parse(String? value) => ThemeMode.values.firstWhere(
    (m) => m.name == value,
    orElse: () => ThemeMode.system,
  );

  static Future<ThemeMode> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return parse(prefs.getString(key));
    } catch (e) {
      logDebug('Could not read theme mode: $e');
      return ThemeMode.system;
    }
  }

  static Future<void> save(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, mode.name);
  }
}

/// The saved mode, read once in `main()` before the first frame (so the app
/// never flashes the wrong theme) and passed in as an override.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);

/// The current Appearance choice. `MaterialApp` watches it; Settings sets it.
final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  /// Applies [mode] at once, then saves it. If saving fails the choice
  /// still applies for this session.
  Future<void> set(ThemeMode mode) async {
    if (mode == state) return;
    state = mode;
    try {
      await ThemeModeStorage.save(mode);
    } catch (e) {
      logDebug('Could not save theme mode: $e');
    }
  }
}
