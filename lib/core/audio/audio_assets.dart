abstract final class AudioAssets {
  static const morningGreeting = 'audio/greeting_morning.mp3';
  static const afternoonGreeting = 'audio/greeting_afternoon.mp3';
  static const eveningGreeting = 'audio/greeting_evening.mp3';
  static const welcome = 'audio/welcome.mp3';
  static const welcomeBack = 'audio/welcome_back.mp3';

  static const breathIn = 'audio/breath_in.mp3';
  static const breathHold = 'audio/breath_hold.mp3';
  static const breathOut = 'audio/breath_out.mp3';
  static const completion = 'audio/activity_complete.mp3';

  static const bodyPreparation = 'audio/body_check_preparation.mp3';
  static const handsandArms = 'audio/hands_arms.mp3';
  static const shouldersandNeck = 'audio/shoulders_neck.mp3';
  static const bellyandChest = 'audio/belly_chest.mp3';
  static const feetandLegs = 'audio/feet_legs.mp3';
  static const faceandJaw = 'audio/face_jaw.mp3';
  static const wholeBody = 'audio/whole_body.mp3';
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

  /// Clip ids that activity steps can name in the database (`audio` key).
  static const byKey = <String, String>{
    'breath_in': breathIn,
    'breath_hold': breathHold,
    'breath_out': breathOut,
    'body_preparation': bodyPreparation,
    'hands_arms': handsandArms,
    'shoulders_neck': shouldersandNeck,
    'belly_chest': bellyandChest,
    'feet_legs': feetandLegs,
    'face_jaw': faceandJaw,
    'whole_body': wholeBody,
    'sight': sight,
    'hear': hear,
    'smell': smell,
    'taste': taste,
    'feel': feel,
  };

  static String breathForLabel(String label) {
    final words = wordsOf(label);
    if (words.contains('hold')) return breathHold;
    if (words.contains('out') || words.contains('exhale')) return breathOut;
    if (words.contains('in') || words.contains('inhale')) return breathIn;
    return '';
  }

  /// The lowercase words of [text], so "Warm up" never matches "arm".
  static List<String> wordsOf(String text) => RegExp(
    r'[a-z]+',
  ).allMatches(text.toLowerCase()).map((m) => m.group(0)!).toList();
}
