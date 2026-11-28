abstract final class AudioAssets {
  static const morningGreeting = 'audio/mornig.mp3';
  static const afternoonGreeting = 'audio/afternoon.mp3';
  static const eveningGreeting = 'audio/evening.mp3';
  static const welcome = 'audio/welcome.mp3';
  static const welcomeBack = 'audio/welcomeback.mp3';

  static const breathIn = 'audio/breath in.mp3';
  static const breathHold = 'audio/Breath_hold.mp3';
  static const breathOut = 'audio/Breath_out.mp3';
  static const completion = 'audio/activity_compleation.mp3';

  static const bodyPreparation = 'audio/Body Check_in_ Preparation.mp3';
  static const handsandArms = 'audio/hands and arms.mp3';
  static const shouldersandNeck = 'audio/shoulders and neck.mp3';
  static const bellyandChest = 'audio/belly and chest.mp3';
  static const feetandLegs = 'audio/feet and legs.mp3';
  static const faceandJaw = 'audio/face and jaw.mp3';
  static const wholeBody = 'audio/whole body.mp3';
  static const sight = 'audio/sight.mp3';
  static const hear = 'audio/hear.mp3';
  static const smell = 'audio/smell.mp3';
  static const taste = 'audio/taste.mp3';
  static const feel = 'audio/feel.mp3';

  static String greetingFor(String period) {
    switch (period.toLowerCase().trim()) {
      case 'morning':
        return morningGreeting;
      case 'afternoon':
        return afternoonGreeting;
      case 'evening':
        return eveningGreeting;
      default:
        return morningGreeting;
    }
  }

  static String breathForLabel(String label) {
    final text = label.toLowerCase();
    if (text.contains('hold')) return breathHold;
    if (text.contains('out') || text.contains('exhale')) return breathOut;
    if (text.contains('in') || text.contains('inhale')) return breathIn;
    return '';
  }
}
