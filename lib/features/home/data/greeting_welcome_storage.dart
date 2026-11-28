import 'package:shared_preferences/shared_preferences.dart';

abstract final class GreetingWelcomeStorage {
  static const _newAccountWindow = Duration(minutes: 10);

  static String _pendingKey(String uid) => 'welcome_pending_$uid';
  static String _seenKey(String uid) => 'welcome_seen_$uid';

  static Future<void> markPending(String uid) async {
    if (uid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingKey(uid), true);
  }

  static Future<void> seedFromAccount(String uid, DateTime? createdAt) async {
    if (uid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_seenKey(uid)) ?? false) return;
    if (prefs.getBool(_pendingKey(uid)) ?? false) return;
    final isNew =
        createdAt != null &&
        DateTime.now().difference(createdAt).inMinutes.abs() <=
            _newAccountWindow.inMinutes;
    if (isNew) {
      await prefs.setBool(_pendingKey(uid), true);
    } else {
      await prefs.setBool(_seenKey(uid), true);
    }
  }

  static Future<bool> shouldPlayWelcome(String uid) async {
    if (uid.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_seenKey(uid)) ?? false) return false;
    final isNew = prefs.getBool(_pendingKey(uid)) ?? false;
    await prefs.setBool(_seenKey(uid), true);
    await prefs.remove(_pendingKey(uid));
    return isNew;
  }
}
