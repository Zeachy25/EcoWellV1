import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Status bar icon colours for what is drawn under the status bar.
///
/// Android's window theme follows the phone's dark mode, not the app's
/// Appearance choice, so screens without an `AppBar` set this themselves.
/// `MaterialApp.builder` adds a default that follows the app theme; wrap a
/// screen in [StatusBarStyle] when its top is always dark (a green header,
/// a photo viewer) or always light (the map).
SystemUiOverlayStyle statusBarStyle({required bool darkBackground}) =>
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      // Android: icon colour. iOS: the brightness of what is behind them.
      statusBarIconBrightness: darkBackground
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: darkBackground ? Brightness.dark : Brightness.light,
    );

class StatusBarStyle extends StatelessWidget {
  const StatusBarStyle({
    super.key,
    required this.darkBackground,
    required this.child,
  });

  final bool darkBackground;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: statusBarStyle(darkBackground: darkBackground),
    child: child,
  );
}
