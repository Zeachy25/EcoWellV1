import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logger.dart';

/// A short chime and two buzzes when EcoWell sees that the person arrived
/// at a green space while the app is open (the adviser's note: "it should
/// make a sound"). In the background the arrival notification already rings
/// and vibrates. Settings → "Arrival sound" turns it off.
class ArrivalAlert {
  ArrivalAlert._();

  static const prefsKey = 'arrival_sound_on';
  static const chime = 'audio/arrival_chime.mp3';

  static AudioPlayer? _player;
  static DateTime? _lastPlayed;

  /// On unless the person turned it off.
  static Future<bool> isOn() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(prefsKey) ?? true;
  }

  /// Plays the chime and vibrates, at most once every 10 seconds (the
  /// geofence and the directions screen may both report the same arrival).
  static Future<void> play() async {
    try {
      if (!await isOn()) return;
      final now = DateTime.now();
      final last = _lastPlayed;
      if (last != null && now.difference(last) < const Duration(seconds: 10)) {
        return;
      }
      _lastPlayed = now;

      unawaited(_buzzTwice());
      final player = _player ??= AudioPlayer();
      // Like a notification: quiet when the phone is on silent, and other
      // audio (music) is only lowered for a moment, not stopped.
      await player.setAudioContext(
        AudioContextConfig(
          respectSilence: true,
          focus: AudioContextConfigFocus.duckOthers,
        ).build(),
      );
      await player.play(AssetSource(chime), volume: 0.8);
    } catch (e) {
      logDebug('Arrival sound failed: $e');
    }
  }

  static Future<void> _buzzTwice() async {
    await HapticFeedback.vibrate();
    await Future<void>.delayed(const Duration(milliseconds: 220));
    await HapticFeedback.vibrate();
  }
}

/// Settings switch: "Arrival sound" (on by default).
final arrivalSoundProvider = AsyncNotifierProvider<ArrivalSoundNotifier, bool>(
  ArrivalSoundNotifier.new,
);

class ArrivalSoundNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ArrivalAlert.isOn();

  Future<void> set(bool on) async {
    state = AsyncData(on);
    final p = await SharedPreferences.getInstance();
    await p.setBool(ArrivalAlert.prefsKey, on);
  }
}
