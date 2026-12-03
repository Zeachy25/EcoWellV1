import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Remembers which parts of the first-time tutorial a user has seen.
///
/// Saved on the phone, one set per account, so a second account on the
/// same phone still gets its own tour.
class TutorialStorage {
  TutorialStorage._();

  /// The EcoWell AI tour on Home.
  static const tour = 'tour';

  /// The tip shown the first time the Map tab opens.
  static const mapTip = 'map_tip';

  /// The tip shown the first time a place is opened.
  static const placeTip = 'place_tip';

  static const _all = [tour, mapTip, placeTip];

  static String _key(String part) {
    final uid = Supabase.instance.client.auth.currentUser?.id ?? 'guest';
    return 'tutorial_${part}_$uid';
  }

  static Future<bool> isDone(String part) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key(part)) ?? false;
  }

  static Future<void> markDone(String part) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(part), true);
  }

  /// "Show app tour again" in Settings: the tour and tips show again.
  static Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    for (final part in _all) {
      await prefs.remove(_key(part));
    }
  }
}
