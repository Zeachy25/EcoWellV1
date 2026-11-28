import '../../../core/audio/audio_assets.dart';
import '../domain/activity_models.dart';

abstract final class ActivityAudio {
  static String forStep(ActivityStep step) {
    // Use only the step title to identify the correct audio.
    final key = step.title.toLowerCase().trim();

    // Body Check / Body Scan
    final bodyAudio = _bodyCheckAudio(key);
    if (bodyAudio.isNotEmpty) {
      return bodyAudio;
    }

    // 5-4-3-2-1 Grounding
    final groundingAudio = _groundingAudio(key);
    if (groundingAudio.isNotEmpty) {
      return groundingAudio;
    }

    return '';
  }

  // --------------------------------------------------
  // BODY CHECK / BODY SCAN AUDIO
  // --------------------------------------------------

  static String _bodyCheckAudio(String key) {
    if (key.contains('body check') || key.contains('preparation')) {
      return AudioAssets.bodyPreparation;
    }

    if (key.contains('feet') ||
        key.contains('foot') ||
        key.contains('legs') ||
        key.contains('leg')) {
      return AudioAssets.feetandLegs;
    }

    if (key.contains('belly') ||
        key.contains('chest') ||
        key.contains('stomach')) {
      return AudioAssets.bellyandChest;
    }

    if (key.contains('hands') ||
        key.contains('hand') ||
        key.contains('arms') ||
        key.contains('arm')) {
      return AudioAssets.handsandArms;
    }

    if (key.contains('shoulders') ||
        key.contains('shoulder') ||
        key.contains('neck')) {
      return AudioAssets.shouldersandNeck;
    }

    if (key.contains('face') || key.contains('jaw')) {
      return AudioAssets.faceandJaw;
    }

    if (key.contains('whole body') || key.contains('body scan')) {
      return AudioAssets.wholeBody;
    }

    return '';
  }

  // --------------------------------------------------
  // 5-4-3-2-1 GROUNDING AUDIO
  // --------------------------------------------------

  static String _groundingAudio(String key) {
    if (key.contains('sight') || key.contains('see')) {
      return AudioAssets.sight;
    }

    if (key.contains('hear') || key.contains('sound') || key.contains('listen')) {
      return AudioAssets.hear;
    }

    if (key.contains('smell') || key.contains('nose')) {
      return AudioAssets.smell;
    }

    if (key.contains('taste') || key.contains('tongue')) {
      return AudioAssets.taste;
    }

    if (key.contains('feel') ||
        key.contains('touch') ||
        key.contains('texture')) {
      return AudioAssets.feel;
    }

    return '';
  }

  // --------------------------------------------------
  // BREATHING AUDIO
  // --------------------------------------------------

  static String forBreathPhase(BreathPhase phase) {
    return AudioAssets.breathForLabel(phase.label);
  }
}