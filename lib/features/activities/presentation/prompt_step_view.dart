import 'dart:async';

import 'package:flutter/material.dart';

import '../domain/activity_models.dart';
import 'activity_audio.dart';
import 'activity_support.dart';

/// A text step: the instruction is shown and read aloud.
class PromptStepView extends StatefulWidget {
  const PromptStepView({
    super.key,
    required this.step,
    required this.isLast,
    required this.onNext,
    this.voice,
  });

  final ActivityStep step;
  final bool isLast;
  final VoidCallback onNext;
  final VoiceGuide? voice;

  @override
  State<PromptStepView> createState() => _PromptStepViewState();
}

class _PromptStepViewState extends State<PromptStepView> {
  void _playPrompt() {
    final asset = ActivityAudio.forStep(widget.step);
    if (asset.isNotEmpty) unawaited(widget.voice?.play(asset));
  }

  @override
  void initState() {
    super.initState();
    _playPrompt();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: .8, end: 1),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.elasticOut,
                      builder: (_, v, child) =>
                          Transform.scale(scale: v, child: child),
                      child: CircleAvatar(
                        radius: 44,
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(Icons.spa, size: 44, color: scheme.primary),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      widget.step.title,
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.step.text,
                      textAlign: TextAlign.center,
                      style: text.bodyLarge,
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _playPrompt,
                      icon: const Icon(Icons.replay),
                      label: const Text('Hear again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: widget.onNext,
              child: Text(widget.isLast ? 'Finish' : 'Next'),
            ),
          ),
        ],
      ),
    );
  }
}
