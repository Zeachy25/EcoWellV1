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
  });
}
