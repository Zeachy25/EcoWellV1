import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/activity_models.dart';
import 'activity_audio.dart';
import 'activity_support.dart';
import 'lungs_view.dart';

/// Guided breathing: animated lungs, a ring that fills each phase, a spoken
/// cue for every phase.
class BreathingStepView extends StatefulWidget {
  const BreathingStepView({
    super.key,
    required this.step,
    required this.onDone,
    this.voice,
  });

  final ActivityStep step;
  final VoidCallback onDone;
  final VoiceGuide? voice;

  @override
  State<BreathingStepView> createState() => _BreathingStepViewState();
}

class _BreathingStepViewState extends State<BreathingStepView>
    with TickerProviderStateMixin {
  late final AnimationController _lungs;
  late final AnimationController _phaseCtl;
  Timer? _timer;
  int _round = 1;
  int _phaseIndex = 0;
  int _secondsLeft = 0;
  bool _paused = false;
  double _lo = 0, _hi = 1;
  double? _target;

  List<BreathPhase> get _phases => widget.step.phases;
  BreathPhase get _phase => _phases[_phaseIndex];

  @override
  void initState() {
    super.initState();
    _lungs = AnimationController(vsync: this, value: 0);
    _phaseCtl = AnimationController(vsync: this);
    if (_phases.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDone());
      return;
    }
    // Normalise each phase's scale to 0..1 for the lungs.
    final tos = _phases.map((p) => p.to).whereType<double>().toList();
    if (tos.isNotEmpty) {
      _lo = tos.reduce((a, b) => a < b ? a : b);
      _hi = tos.reduce((a, b) => a > b ? a : b);
    }
    _enterPhase();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lungs.dispose();
    _phaseCtl.dispose();
    super.dispose();
  }

  void _enterPhase() {
    _secondsLeft = _phase.seconds;
    _phaseCtl
      ..duration = Duration(seconds: _phase.seconds)
      ..forward(from: 0);
    _target = _expansionFor(_phase);
    if (_target != null) {
      _lungs.animateTo(
        _target!,
        duration: Duration(seconds: _phase.seconds),
        curve: Curves.easeInOut,
      );
    }
    final asset = ActivityAudio.forBreathPhase(_phase);
    if (asset.isNotEmpty) unawaited(widget.voice?.play(asset));
  }

  /// 0..1 lung fullness for a phase. Uses the phase's `to` value when it has
  /// one, otherwise guesses from the label. Hold phases return null (stay put).
  double? _expansionFor(BreathPhase p) {
    final to = p.to;
    if (to != null && _hi > _lo) {
      return ((to - _lo) / (_hi - _lo)).clamp(0.0, 1.0).toDouble();
    }
    final l = p.label.toLowerCase();
    if (l.contains('out') || l.contains('exhale')) return 0.0;
    if (l.contains('in') || l.contains('inhale')) return 1.0;
    return null;
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    if (_paused) {
      _lungs.stop();
      _phaseCtl.stop();
      widget.voice?.stop();
    } else {
      _phaseCtl.forward();
      if (_target != null) {
        _lungs.animateTo(
          _target!,
          duration: Duration(seconds: _secondsLeft),
          curve: Curves.easeInOut,
        );
      }
    }
  }

  void _tick() {
    if (_paused || !mounted) return;
    if (_secondsLeft > 1) {
      setState(() => _secondsLeft--);
    } else {
      _nextPhase();
    }
  }

  void _nextPhase() {
    var next = _phaseIndex + 1;
    var round = _round;
    if (next >= _phases.length) {
      next = 0;
      round++;
    }
    if (round > widget.step.rounds) {
      _timer?.cancel();
      HapticFeedback.mediumImpact();
      widget.onDone();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _phaseIndex = next;
      _round = round;
    });
    _enterPhase();
  }

  @override
  Widget build(BuildContext context) {
    if (_phases.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final mq = MediaQuery.of(context).size;
    // Lung stage size from the screen, not from a LayoutBuilder.
    final raw = mq.height * .36;
    final stage = (raw < mq.width - 64 ? raw : mq.width - 64)
        .clamp(150.0, 300.0)
        .toDouble();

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
                    Text(widget.step.title, style: text.titleMedium),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 1; i <= widget.step.rounds; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: i == _round ? 24 : 10,
                            height: 10,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              color: i < _round
                                  ? scheme.primary
                                  : i == _round
                                  ? scheme.primary.withValues(alpha: .6)
                                  : scheme.outlineVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    LungsView(expansion: _lungs, ring: _phaseCtl, size: stage),
                    const SizedBox(height: 16),
                    Text(
                      _phase.label,
                      style: text.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '$_secondsLeft',
                      style: text.displayMedium?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton.tonalIcon(
                // Your app theme gives FilledButton an infinite minimum width,
                // which cannot live inside a Row, so override it here.
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _togglePause,
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                label: Text(_paused ? 'Resume' : 'Pause'),
              ),
              const SizedBox(width: 12),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () {
                  _timer?.cancel();
                  widget.onDone();
                },
                child: const Text('Skip'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
