import 'package:ecowell/core/audio/audio_assets.dart';
import 'package:ecowell/features/activities/domain/activity_models.dart';
import 'package:ecowell/features/activities/presentation/activity_audio.dart';
import 'package:flutter_test/flutter_test.dart';

ActivityStep _prompt(String title, {String audio = ''}) =>
    ActivityStep(kind: 'prompt', title: title, audio: audio);

void main() {
  group('ActivityAudio.forStep', () {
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
        ActivityAudio.forStep(_prompt('Face and jaw')),
        AudioAssets.faceandJaw,
      );
      expect(
        ActivityAudio.forStep(_prompt('Feet and legs')),
        AudioAssets.feetandLegs,
      );
      expect(
        ActivityAudio.forStep(_prompt('Hands and arms')),
        AudioAssets.handsandArms,
      );
    });

    test('maps the senses', () {
      expect(
        ActivityAudio.forStep(_prompt('Notice what you can hear')),
        AudioAssets.hear,
      );
      expect(
        ActivityAudio.forStep(_prompt('Name 5 things you can see')),
        AudioAssets.sight,
      );
    });

    test('an audio key from the database wins over the title', () {
      expect(
        ActivityAudio.forStep(_prompt('Warm up', audio: 'hands_arms')),
        AudioAssets.handsandArms,
      );
    });

    test('an unknown audio key falls back to the title', () {
      expect(
        ActivityAudio.forStep(_prompt('Feet and legs', audio: 'nope')),
        AudioAssets.feetandLegs,
      );
    });

    test('matches whole words only', () {
      expect(ActivityAudio.forStep(_prompt('Warm up')), isEmpty);
      expect(ActivityAudio.forStep(_prompt('Heart rate')), isEmpty);
      expect(ActivityAudio.forStep(_prompt('Pause')), isEmpty);
    });

    test('reads the audio key from JSON', () {
      final step = ActivityStep.fromJson(const {
        'kind': 'prompt',
        'title': 'Warm up',
        'audio': ' feet_legs ',
      });
      expect(ActivityAudio.forStep(step), AudioAssets.feetandLegs);
    });
  });

  group('ActivityAudio.forBreathPhase', () {
    test('maps breathing phases', () {
      expect(
        ActivityAudio.forBreathPhase(
          const BreathPhase(label: 'Breathe out', seconds: 6),
        ),
        AudioAssets.breathOut,
      );
    });

    test('an audio key wins over the label', () {
      expect(
        ActivityAudio.forBreathPhase(
          const BreathPhase(label: 'Rest', seconds: 4, audio: 'breath_hold'),
        ),
        AudioAssets.breathHold,
      );
    });
  });
}
