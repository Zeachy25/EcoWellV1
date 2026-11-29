import 'package:flutter/foundation.dart';

/// Writes a diagnostic line to the console in debug builds only.
///
/// Use this instead of `print` or `debugPrint`: `debugPrint` still writes
/// to the device log in release builds, where messages can include user
/// data or server errors. Same signature as `debugPrint`, so it can also be
/// passed as a callback.
void logDebug(String? message, {int? wrapWidth}) {
  if (kDebugMode) debugPrint(message, wrapWidth: wrapWidth);
}
