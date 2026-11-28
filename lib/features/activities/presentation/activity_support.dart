import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../domain/activity_models.dart';

class VoiceClip {
  const VoiceClip._(this.path, this._isAsset);

  factory VoiceClip.asset(String path) => VoiceClip._(path, true);
  factory VoiceClip.file(String path) => VoiceClip._(path, false);

  final String path;
  final bool _isAsset;

  Source get source => _isAsset ? AssetSource(path) : DeviceFileSource(path);
}

class VoiceGuide {
  final AudioPlayer _player = AudioPlayer();
  bool enabled = true;
  int _generation = 0;
  Completer<void>? _activeCompletion;

  Future<void> play(String asset) => playSequence([VoiceClip.asset(asset)]);

  Future<void> playSequence(List<VoiceClip> clips) async {
    if (!enabled) return;
    await stop();
    final generation = _generation;
    for (final clip in clips) {
      if (!enabled || generation != _generation || clip.path.trim().isEmpty) {
        return;
      }
      await _playClip(clip, generation);
    }
  }

  Future<bool> playFile(String path) async {
    if (!enabled) return false;
    await stop();
    final generation = _generation;
    try {
      await _player.play(DeviceFileSource(path));
      return generation == _generation;
    } catch (_) {
      return false;
    }
  }

  Future<void> _playClip(VoiceClip clip, int generation) async {
    final completer = Completer<void>();
    _activeCompletion = completer;
    var started = false;
    final stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!started ||
          generation != _generation ||
          completer.isCompleted ||
          (state != PlayerState.completed && state != PlayerState.stopped)) {
        return;
      }
      completer.complete();
    });
    final completeSub = _player.onPlayerComplete.listen((_) {
      if (generation == _generation && !completer.isCompleted) {
        completer.complete();
      }
    });
    try {
      await _player.play(clip.source);
      started = true;
      await completer.future;
    } catch (_) {
    } finally {
      await stateSub.cancel();
      await completeSub.cancel();
      if (identical(_activeCompletion, completer)) _activeCompletion = null;
    }
  }

  Future<void> stop() async {
    _generation++;
    final completion = _activeCompletion;
    if (completion != null && !completion.isCompleted) completion.complete();
    _activeCompletion = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
    _player.dispose();
  }
}

IconData activityIcon(Activity a) {
  final t = a.title.toLowerCase();
  bool has(List<String> k) => k.any(t.contains);
  if (has(['box', 'square'])) return Icons.crop_square_rounded;
  if (has(['4-7-8', '478', 'sleep', 'wind down', 'bed'])) return Icons.bedtime;
  if (has(['belly', 'diaphragm', 'abdominal'])) return Icons.self_improvement;
  if (has(['nostril', 'alternate'])) return Icons.compare_arrows;
  if (has(['pursed', 'lip'])) return Icons.bubble_chart;
  if (has(['5-4-3-2-1', '54321', 'senses', 'five'])) return Icons.visibility;
  if (has(['body', 'scan'])) return Icons.accessibility_new;
  if (has(['touch', 'texture', 'hand', 'object'])) return Icons.pan_tool;
  if (has(['color', 'colour'])) return Icons.palette;
  if (has(['sound', 'listen', 'hear'])) return Icons.hearing;
  if (has(['feet', 'foot', 'ground', 'earth'])) return Icons.directions_walk;
  return a.type == 'grounding' ? Icons.spa : Icons.air;
}
