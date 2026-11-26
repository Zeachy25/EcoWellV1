import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../domain/activity_models.dart';

/// Thin wrapper around text-to-speech. Fails silently: voice is a bonus,
/// never a reason for an exercise to break.
class VoiceGuide {
  final FlutterTts _tts = FlutterTts();
  bool enabled = true;
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.4); // slow and calm
    await _tts.setPitch(0.95);
    await _tts.setVolume(1.0);
  }

  Future<void> speak(String text) async {
    if (!enabled || text.trim().isEmpty) return;
    try {
      await _init();
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void dispose() => stop();
}

/// Picks an icon that matches what the activity actually is, going by its
/// title. Falls back to the activity type.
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