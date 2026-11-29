import 'dart:io';

import 'package:ecowell/core/audio/audio_assets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioAssets', () {
    test('maps greeting periods to bundled clips', () {
      expect(AudioAssets.greetingFor('morning'), AudioAssets.morningGreeting);
      expect(
        AudioAssets.greetingFor('afternoon'),
        AudioAssets.afternoonGreeting,
      );
      expect(AudioAssets.greetingFor('evening'), AudioAssets.eveningGreeting);
    });

    test('maps breathing labels to bundled clips', () {
      expect(AudioAssets.breathForLabel('Breathe in'), AudioAssets.breathIn);
      expect(AudioAssets.breathForLabel('Hold'), AudioAssets.breathHold);
      expect(AudioAssets.breathForLabel('Breathe out'), AudioAssets.breathOut);
      expect(AudioAssets.breathForLabel('Pause'), isEmpty);
    });

    test('breathing labels match whole words only', () {
      // "begin" and "into" contain "in"; "about" contains "out".
      expect(AudioAssets.breathForLabel('Begin slowly'), isEmpty);
      expect(AudioAssets.breathForLabel('Settle into it'), isEmpty);
      expect(AudioAssets.breathForLabel('Think about it'), isEmpty);
    });

    test('every clip path exists in assets/', () {
      final paths = {
        AudioAssets.morningGreeting,
        AudioAssets.afternoonGreeting,
        AudioAssets.eveningGreeting,
        AudioAssets.welcome,
        AudioAssets.welcomeBack,
        AudioAssets.completion,
        ...AudioAssets.byKey.values,
      };
      for (final path in paths) {
        expect(File('assets/$path').existsSync(), isTrue, reason: path);
      }
    });
  });
}
