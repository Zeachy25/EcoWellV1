import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/audio_assets.dart';
import '../../../core/logger.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../visit/data/visit_repository.dart';
import '../data/activity_repository.dart';
import '../domain/activity_models.dart';
import 'activity_support.dart';
import 'animated_lungs_icon.dart';
import 'breathing_step_view.dart';
import 'completion_celebration.dart';
import 'prompt_step_view.dart';

/// Runs an activity: intro -> each step -> reward screen.
/// When it ends, the completion is saved (and linked to your open visit).
class ActivityRunnerScreen extends ConsumerStatefulWidget {
  const ActivityRunnerScreen({super.key, required this.activity});

  final Activity activity;

  @override
  ConsumerState<ActivityRunnerScreen> createState() =>
      _ActivityRunnerScreenState();
}

class _ActivityRunnerScreenState extends ConsumerState<ActivityRunnerScreen> {
  /// -1 = intro screen, 0.. = step number
  int _index = -1;
  bool _done = false;
  final VoiceGuide _voice = VoiceGuide();

  // ---- TEMPORARY DEBUG (set to false or delete once the lungs show) ----
  static const bool _kDebug = true;
  String? _lastError;
  void Function(FlutterErrorDetails)? _prevOnError;

  @override
  void initState() {
    super.initState();
    if (!_kDebug) return;
    _prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      _prevOnError?.call(details);
      final msg = details.exceptionAsString();
      if (_lastError != null) return; // keep the FIRST error
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastError == null) setState(() => _lastError = msg);
      });
    };
  }

  String get _debugInfo {
    if (_index < 0 || _index >= _a.steps.length) return 'intro/finished';
    final st = _a.steps[_index];
    return 'step "${st.title}" breathing=${st.isBreathing} '
        'phases=${st.phases.length} rounds=${st.rounds} '
        'secs=${st.phases.map((p) => p.seconds).toList()} '
        'to=${st.phases.map((p) => p.to).toList()}';
  }

  Activity get _a => widget.activity;

  @override
  void dispose() {
    if (_kDebug) FlutterError.onError = _prevOnError;
    _voice.dispose();
    super.dispose();
  }

  void _start() {
    setState(() => _index = 0);
  }

  void _next() {
    if (_index + 1 >= _a.steps.length) {
      _finish();
    } else {
      setState(() => _index++);
    }
  }

  Future<void> _finish() async {
    if (_done) return;
    setState(() => _done = true);
    unawaited(_voice.play(AudioAssets.completion));
    try {
      final active = await ref.read(visitRepositoryProvider).fetchActiveVisit();
      await ref
          .read(activityRepositoryProvider)
          .logCompletion(_a.id, visitId: active?.visitId);
      ref.invalidate(dashboardProvider);
    } catch (e) {
      // Not critical: the user still completed the exercise.
      logDebug('Could not save activity: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_a.title),
        actions: [
          IconButton(
            tooltip: _voice.enabled
                ? 'Mute voice guide'
                : 'Turn on voice guide',
            icon: Icon(_voice.enabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              setState(() => _voice.enabled = !_voice.enabled);
              if (!_voice.enabled) _voice.stop();
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(child: SafeArea(child: _buildBody())),
          if (_kDebug && _lastError != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: _lastError != null
                    ? Colors.red.shade900
                    : Colors.black.withValues(alpha: .75),
                padding: const EdgeInsets.all(8),
                child: Text(
                  _lastError != null
                      ? 'ERROR: $_lastError\n$_debugInfo'
                      : 'DEBUG: $_debugInfo',
                  maxLines: 14,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_done) return _buildFinished();
    if (_index < 0) return _buildIntro();

    final step = _a.steps[_index];
    final isLast = _index == _a.steps.length - 1;

    return Column(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(end: (_index + 1) / _a.steps.length),
          duration: const Duration(milliseconds: 500),
          builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6),
        ),
        Expanded(
          child: step.isBreathing
              ? BreathingStepView(
                  key: ValueKey('step-$_index'),
                  step: step,
                  voice: _voice,
                  onDone: _next,
                )
              : PromptStepView(
                  key: ValueKey('step-$_index'),
                  step: step,
                  voice: _voice,
                  isLast: isLast,
                  onNext: _next,
                ),
        ),
      ],
    );
  }

  Widget _buildIntro() {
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
                    _a.type == 'breathing'
                        ? const AnimatedLungsIcon(size: 140)
                        : Container(
                            width: 140,
                            height: 140,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: scheme.primaryContainer,
                            ),
                            child: Icon(
                              activityIcon(_a),
                              size: 64,
                              color: scheme.primary,
                            ),
                          ),
                    const SizedBox(height: 24),
                    Text(
                      _a.title,
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _a.description,
                      textAlign: TextAlign.center,
                      style: text.bodyLarge,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: [
                        Chip(
                          avatar: const Icon(Icons.timer_outlined, size: 18),
                          label: Text(_a.durationText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Find a comfortable spot. Turn your sound on to be '
                      'guided by voice. You can stop at any time.',
                      textAlign: TextAlign.center,
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _a.steps.isEmpty ? null : _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinished() {
    return CelebrationView(
      activity: _a,
      onDone: () => context.pop(true),
      onRepeat: () => setState(() {
        _done = false;
        _index = -1;
      }),
    );
  }
}
