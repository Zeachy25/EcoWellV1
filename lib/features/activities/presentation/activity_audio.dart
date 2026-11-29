import '../../../core/audio/audio_assets.dart';
import '../domain/activity_models.dart';

/// Picks the bundled voice clip for an activity step.
///
/// A step can name its clip with the `audio` key in the database JSON (see
/// `AudioAssets.byKey`), and that exact id always wins. Without it, the clip
/// is guessed from whole words of the step title, so "Warm up" does not
/// match "arm" and "Heart rate" does not match "hear".
abstract final class ActivityAudio {
  static String forStep(ActivityStep step) {
    final byKey = AudioAssets.byKey[step.audio];
    if (byKey != null) return byKey;

    final words = AudioAssets.wordsOf(step.title);
    final phrase = ' ${words.join(' ')} ';

    final bodyAudio = _bodyCheckAudio(words.toSet(), phrase);
    if (bodyAudio.isNotEmpty) return bodyAudio;

    return _groundingAudio(words.toSet());
  }

  static String forBreathPhase(BreathPhase phase) {
    return AudioAssets.byKey[phase.audio] ??
        AudioAssets.breathForLabel(phase.label);
  }

  // ---- body check / body scan --------------------------------------------

  static String _bodyCheckAudio(Set<String> words, String phrase) {
    bool any(List<String> options) => options.any(words.contains);

    if (phrase.contains(' body check ') || words.contains('preparation')) {
      return AudioAssets.bodyPreparation;
    }
    if (any(const ['feet', 'foot', 'legs', 'leg'])) {
      return AudioAssets.feetandLegs;
    }
    if (any(const ['belly', 'chest', 'stomach'])) {
      return AudioAssets.bellyandChest;
    }
    if (any(const ['hands', 'hand', 'arms', 'arm'])) {
      return AudioAssets.handsandArms;
    }
    if (any(const ['shoulders', 'shoulder', 'neck'])) {
      return AudioAssets.shouldersandNeck;
    }
    if (any(const ['face', 'jaw'])) {
      return AudioAssets.faceandJaw;
    }
    if (phrase.contains(' whole body ') || phrase.contains(' body scan ')) {
      return AudioAssets.wholeBody;
    }
    return '';
  }

  // ---- 5-4-3-2-1 grounding -----------------------------------------------

  static String _groundingAudio(Set<String> words) {
    bool any(List<String> options) => options.any(words.contains);

    if (any(const ['sight', 'see', 'seeing'])) return AudioAssets.sight;
    if (any(const ['hear', 'hearing', 'sound', 'sounds', 'listen'])) {
      return AudioAssets.hear;
    }
    if (any(const ['smell', 'smells', 'nose'])) return AudioAssets.smell;
    if (any(const ['taste', 'tastes', 'tongue'])) return AudioAssets.taste;
    if (any(const ['feel', 'feeling', 'touch', 'texture', 'textures'])) {
      return AudioAssets.feel;
    }
    return '';
  }
}
