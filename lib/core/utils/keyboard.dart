import 'package:flutter/widgets.dart';

/// Closes the keyboard and gives it a moment to hand over the word still
/// being typed. Some Android keyboards (voice typing, swipe, word
/// suggestions) only send the last word when typing ends, so reading a text
/// field right after tapping Post could miss it ("Relax lang sak").
Future<void> finishTyping() async {
  FocusManager.instance.primaryFocus?.unfocus();
  await Future<void>.delayed(const Duration(milliseconds: 200));
}
