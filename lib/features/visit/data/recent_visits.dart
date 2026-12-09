import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How many visit screens are open right now, wherever they were opened
/// from (arrival, Home's visit card, a place's page, directions).
/// The app never opens a second visit on top of one that is showing.
final visitScreensOpen = ValueNotifier<int>(0);

/// Remembers, per place, when a visit was finished or cancelled and when
/// the arrival pop-up was answered with "Maybe later" / "Later".
///
/// Indoors or at the edge of a place the GPS can drift outside and back in,
/// which looks like a new arrival. These times stop the pop-up from coming
/// back again and again while the user is still standing there.
class RecentVisits {
  RecentVisits({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;

  /// No new arrival pop-up at the same place for this long.
  static const cooldown = Duration(minutes: 30);

  static const _closedKey = 'visit_closed_at_';
  static const _finishedKey = 'visit_finished_at_';
  static const _laterKey = 'arrival_later_at_';

  final Map<String, DateTime> _times = {};

  /// Notifies Home when a time changed (its "You're here" card may hide).
  final changes = ValueNotifier<int>(0);

  /// A visit at [placeId] was finished ([finished]) or cancelled.
  Future<void> markClosed(String placeId, {required bool finished}) async {
    await _set('$_closedKey$placeId');
    if (finished) await _set('$_finishedKey$placeId');
  }

  /// The user chose "Maybe later" on the arrival pop-up or notification.
  Future<void> markLater(String placeId) => _set('$_laterKey$placeId');

  /// Saves "Later" from the notification button. Runs in the background
  /// (EcoWell's screen is not open), so it only writes to the phone.
  static Future<void> markLaterInBackground(String placeId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      '$_laterKey$placeId',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Whether the arrival pop-up should stay away from [placeId]: a visit
  /// there closed, or the user said "Later", less than [cooldown] ago.
  /// Also true after the app was closed and opened again.
  Future<bool> quietAt(String placeId) async {
    await _reload(); // "Later" may have been saved from the notification
    return _recent('$_closedKey$placeId') || _recent('$_laterKey$placeId');
  }

  /// Whether a visit at [placeId] was finished less than [cooldown] ago.
  /// Home then hides "You're here · Check in": the user just checked in
  /// and out. (After a cancel the card stays, in case it was a mistake.)
  /// Read from memory; call [load] once at start.
  bool finishedRecently(String placeId) =>
      _recent('$_finishedKey$placeId');

  /// Reads the saved times once, so [finishedRecently] works right away.
  Future<void> load() => _reload();

  bool _recent(String key) {
    final at = _times[key];
    if (at == null) return false;
    final age = _now().difference(at);
    return !age.isNegative && age < cooldown;
  }

  Future<void> _set(String key) async {
    _times[key] = _now();
    changes.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(key, _times[key]!.millisecondsSinceEpoch);
    } catch (_) {
      // Kept in memory for this app start either way.
    }
  }

  Future<void> _reload() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(_closedKey) &&
            !key.startsWith(_finishedKey) &&
            !key.startsWith(_laterKey)) {
          continue;
        }
        final ms = prefs.getInt(key);
        if (ms == null) continue;
        final at = DateTime.fromMillisecondsSinceEpoch(ms);
        final known = _times[key];
        if (known == null || at.isAfter(known)) _times[key] = at;
      }
    } catch (_) {}
  }
}

final recentVisitsProvider = Provider<RecentVisits>((ref) => RecentVisits());
