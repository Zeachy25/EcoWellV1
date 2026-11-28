import 'package:ecowell/core/audio/audio_assets.dart';
import 'package:ecowell/features/activities/domain/activity_models.dart';
import 'package:ecowell/features/activities/presentation/activity_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ActivityAudio', () {
    test('maps body-scan steps to bundled clips', () {
      expect(
        ActivityAudio.forStep(
          const ActivityStep(
            kind: 'prompt',
            title: 'Body Check-in',
            text: 'Preparation',
          ),
        ),
        AudioAssets.bodyPreparation,
      );
      expect(
        ActivityAudio.forStep(
          const ActivityStep(kind: 'prompt', title: 'Face and chest', text: ''),
        ),
        AudioAssets.faceChest,
      );
      expect(
        ActivityAudio.forStep(
          const ActivityStep(kind: 'prompt', title: 'Feet and legs', text: ''),
        ),
        AudioAssets.feetLegs,
      );
    });

    test('maps senses and breathing phases', () {
      expect(
        ActivityAudio.forStep(
          const ActivityStep(
            kind: 'prompt',
            title: 'Notice what you can hear',
            text: '',
          ),
        ),
        AudioAssets.hearing,
      );
      expect(
        ActivityAudio.forBreathPhase(
          const BreathPhase(label: 'Breathe out', seconds: 6),
        ),
        AudioAssets.breathOut,
      );
    });

    test('returns no clip when nothing matches', () {
      expect(
        ActivityAudio.forStep(
          const ActivityStep(kind: 'prompt', title: 'Pause', text: ''),
        ),
        isEmpty,
      );
    });
  });
}
