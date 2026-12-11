import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/location_service.dart';
import '../../../core/utils/format.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../weather/data/weather_providers.dart';
import '../../weather/domain/weather_models.dart';
import '../domain/ai_message.dart';
import '../domain/suggestion_timing.dart';
import 'ai_consent_repository.dart';
import 'ai_repository.dart';

/// Up to 5 nearby green spaces, nearest first, as the assistant reads them:
/// "Capitol Park (Park, 1.2 km away, quiet 4.3/5)". Empty without places.
Future<List<String>> aiNearbyContext(List<GreenSpace> spaces) async {
  if (spaces.isEmpty) return const [];
  Position? position;
  try {
    position = await LocationService.positionIfPermitted().timeout(
      const Duration(seconds: 1),
    );
  } catch (_) {}
  double? meters(GreenSpace s) => position == null
      ? null
      : Geolocator.distanceBetween(
          position.latitude,
          position.longitude,
          s.lat,
          s.lng,
        );
  final ordered = [...spaces];
  if (position != null) {
    ordered.sort((a, b) => meters(a)!.compareTo(meters(b)!));
  }
  String describe(GreenSpace space) {
    final parts = [space.categoryLabel];
    final m = meters(space);
    if (m != null) parts.add('${formatDistance(m)} away');
    final quiet = space.quietScoreAvg;
    if (quiet != null) parts.add('quiet ${quiet.toStringAsFixed(1)}/5');
    return '${space.name} (${parts.join(', ')})';
  }

  return [for (final space in ordered.take(5)) describe(space)];
}

/// Current weather as short text for the assistant.
String? aiWeatherText(WeatherData? w) {
  if (w == null) return null;
  return '${w.tempC.round()}°C, ${w.description.toLowerCase()}, '
      'humidity ${w.humidity}%, UV index ${w.uvIndex.round()}, '
      'rain ${w.precipitationMm.toStringAsFixed(1)} mm';
}

/// Messages the assistant wrote first, like a Messenger chat head: how many
/// are unread (the red count on the assistant bubble) and the newest one,
/// shown for a few seconds as a message beside the bubble.
class AiInbox extends ChangeNotifier {
  int _unread = 0;
  String? _preview;
  int _previewId = 0;
  bool _chatOpen = false;
  String _uid = '';

  /// The red count on the assistant bubble.
  int get unread => _unread;

  /// The newest message to pop out beside the bubble, until shown.
  String? get preview => _preview;

  /// Goes up with every new preview (so the bubble shows each one once).
  int get previewId => _previewId;

  /// Messages that arrived while the chat is open (the chat adds them).
  final _forChat = StreamController<List<AiMessage>>.broadcast();
  Stream<List<AiMessage>> get forChat => _forChat.stream;

  String get _key => 'ai_unread_$_uid';

  static String _currentUid() {
    try {
      return Supabase.instance.client.auth.currentUser?.id ?? '';
    } catch (_) {
      return ''; // Supabase not started (tests)
    }
  }

  /// Reads the saved count for the signed-in user.
  Future<void> load() async {
    _uid = _currentUid();
    if (_uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _unread = prefs.getInt(_key) ?? 0;
      notifyListeners();
    } catch (_) {}
  }

  /// New messages from the assistant. One arrival counts once, even when
  /// it has two short messages (like one Messenger notification).
  void receive(List<AiMessage> messages) {
    if (messages.isEmpty) return;
    if (_chatOpen) {
      _forChat.add(messages);
      return;
    }
    _unread += 1;
    _preview = messages.first.content.trim();
    _previewId++;
    unawaited(_save());
    notifyListeners();
  }

  /// The bubble has shown the preview; it stays hidden after this.
  void previewShown() {
    if (_preview == null) return;
    _preview = null;
    notifyListeners();
  }

  /// The chat is showing: everything is read.
  void chatOpened() {
    _chatOpen = true;
    _preview = null;
    if (_unread != 0) {
      _unread = 0;
      unawaited(_save());
    }
    notifyListeners();
  }

  void chatClosed() => _chatOpen = false;

  Future<void> _save() async {
    if (_uid.isEmpty) {
      _uid = _currentUid();
      if (_uid.isEmpty) return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_key, _unread);
    } catch (_) {}
  }

  @override
  void dispose() {
    _forChat.close();
    super.dispose();
  }
}

final aiInboxProvider = Provider<AiInbox>((ref) {
  final inbox = AiInbox();
  final sub = ref.watch(aiRepositoryProvider).arrivals.listen(inbox.receive);
  ref.onDispose(() {
    sub.cancel();
    inbox.dispose();
  });
  return inbox;
});

/// When the assistant writes first.
///
/// - A suggestion: around the time the user usually visits a green space
///   (from their visit history), and only when the weather then is good
///   for being outside (see [planSuggestion]). Without a habit yet:
///   mornings and late afternoons with good weather. Once per day per
///   time, when EcoWell is open; the server keeps them 4 hours apart.
/// - After "Check my stress": a message about the result. Without a
///   connection it is sent when the phone is back online (within 2 hours).
/// Nothing happens unless the user allowed AI features.
class AiNudges {
  AiNudges(this._ref);

  final Ref _ref;
  bool _busy = false;

  static const _lastSuggestKey = 'ai_suggest_last';
  static const _pendingCheckKey = 'ai_pending_check';

  Future<bool> _allowed() async {
    if (!_ref.read(isOnlineProvider)) return false;
    try {
      return await _ref.read(aiConsentRepositoryProvider).isGiven();
    } catch (_) {
      return false;
    }
  }

  Future<List<String>> _nearby() async {
    try {
      final spaces = await _ref
          .read(greenSpacesProvider.future)
          .timeout(const Duration(seconds: 3));
      return aiNearbyContext(spaces);
    } catch (_) {
      return const [];
    }
  }

  String? _weather() {
    try {
      return aiWeatherText(_ref.read(weatherProvider).value);
    } catch (_) {
      return null;
    }
  }

  /// Start times of the user's finished visits (last 60 days), to find
  /// their usual time. Empty when they cannot be loaded.
  Future<List<DateTime>> _visitStarts() async {
    try {
      final since = DateTime.now().subtract(const Duration(days: 60));
      final rows = await Supabase.instance.client
          .from('visits')
          .select('entry_time')
          .eq('status', 'completed')
          .gte('entry_time', since.toUtc().toIso8601String())
          .order('entry_time', ascending: false)
          .limit(60)
          .timeout(const Duration(seconds: 6));
      return [
        for (final r in rows)
          if (DateTime.tryParse('${r['entry_time']}') case final t?)
            t.toLocal(),
      ];
    } catch (e) {
      logDebug('Visit times for suggestions not loaded: $e');
      return const [];
    }
  }

  /// A suggestion, when it is around the user's usual visit time (or a
  /// default time) and the weather then is good for being outside.
  Future<void> maybeSuggest() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await _allowed()) return;
      WeatherForecast? forecast;
      WeatherData? current;
      try {
        forecast = _ref.read(weatherForecastProvider).value;
        current = _ref.read(weatherProvider).value ?? forecast?.current;
      } catch (_) {}
      final plan = planSuggestion(
        now: DateTime.now(),
        usualHour: usualVisitHour(await _visitStarts()),
        forecast: forecast?.hourly ?? const [],
        current: current,
      );
      if (plan == null) return; // not the time, or the weather is not good
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_lastSuggestKey) == plan.slot) return;
      await prefs.setString(_lastSuggestKey, plan.slot); // once per slot
      await _ref
          .read(aiRepositoryProvider)
          .nudge(
            kind: AiMessageKind.suggestion,
            nearby: await _nearby(),
            weather: aiWeatherText(current),
            timing: plan.reason,
          );
    } catch (e) {
      logDebug('Suggestion not sent: $e');
    } finally {
      _busy = false;
    }
  }

  /// A message about the stress check just taken ([score] 0-16).
  Future<void> afterStressCheck(int score) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final consent = await _ref.read(aiConsentRepositoryProvider).isGiven();
      if (!consent) return;
    } catch (_) {
      return;
    }
    if (!_ref.read(isOnlineProvider)) {
      await _keepCheck(prefs, score);
      return;
    }
    try {
      await _ref
          .read(aiRepositoryProvider)
          .nudge(
            kind: AiMessageKind.stressCheck,
            nearby: await _nearby(),
            weather: _weather(),
            checkScore: score,
          );
      await prefs.remove(_pendingCheckKey);
    } on AiException catch (e) {
      if (e.code == 'offline' || e.code == 'timeout') {
        await _keepCheck(prefs, score);
      }
      logDebug('Stress check message not sent: $e');
    } catch (e) {
      await _keepCheck(prefs, score);
      logDebug('Stress check message not sent: $e');
    }
  }

  Future<void> _keepCheck(SharedPreferences prefs, int score) => prefs
      .setString(_pendingCheckKey, '$score|${DateTime.now().millisecondsSinceEpoch}');

  /// Sends a stress check message that waited for the connection.
  Future<void> retryPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingCheckKey);
    if (raw == null) return;
    final parts = raw.split('|');
    final score = int.tryParse(parts.first);
    final at = int.tryParse(parts.length > 1 ? parts[1] : '');
    final fresh =
        at != null &&
        DateTime.now().millisecondsSinceEpoch - at < 2 * 60 * 60 * 1000;
    if (score == null || !fresh) {
      await prefs.remove(_pendingCheckKey);
      return;
    }
    if (!_ref.read(isOnlineProvider)) return;
    await afterStressCheck(score);
  }
}

final aiNudgesProvider = Provider<AiNudges>(AiNudges.new);
