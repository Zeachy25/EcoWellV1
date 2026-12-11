import 'dart:async';

import 'package:flutter/foundation.dart';

/// True while Home's spoken greeting is being prepared or is playing. The
/// main frame waits for it before showing the location screen, so the
/// greeting is heard on Home and never talks over another screen.
final homeGreetingBusy = ValueNotifier<bool>(false);

/// Waits until the greeting is done, or [limit] at most.
Future<void> waitForHomeGreeting({
  Duration limit = const Duration(seconds: 8),
}) async {
  if (!homeGreetingBusy.value) return;
  final done = Completer<void>();
  void listener() {
    if (!homeGreetingBusy.value && !done.isCompleted) done.complete();
  }

  homeGreetingBusy.addListener(listener);
  try {
    await done.future.timeout(limit, onTimeout: () {});
  } finally {
    homeGreetingBusy.removeListener(listener);
  }
}
