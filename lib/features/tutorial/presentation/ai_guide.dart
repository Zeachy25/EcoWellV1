import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/utils/responsive.dart';
import '../../ai/presentation/ai_assets.dart';

/// What a step of the guide looks like.
enum GuideKind {
  /// EcoWell AI says hi: "Show me around" / "Maybe later".
  greeting,

  /// One stop of the tour: "N OF M", "Skip tour" / "Next".
  stop,

  /// Last step: question chips + "Finish".
  ask,

  /// A single one-time tip: "Got it".
  tip,
}

/// One card of the EcoWell AI guide. [text] may mark words as bold with
/// `**double stars**`.
class GuideStep {
  const GuideStep({required this.kind, required this.text, this.target});

  final GuideKind kind;
  final String text;

  /// The widget to highlight. Null (or not on screen) shows the card
  /// without a highlight.
  final GlobalKey? target;
}

/// How the guide ended.
class GuideResult {
  const GuideResult({required this.completed, this.question});

  /// True for "Show me around" + every stop, "Finish", "Got it", or a
  /// question. False for "Maybe later" / "Skip tour" / back.
  final bool completed;

  /// Index into the questions when a chip was tapped.
  final int? question;
}

/// The EcoWell AI tour and tips: dims the screen, highlights one widget at
/// a time, and shows a card with the EcoWell AI mascot. The text is fixed,
/// so it works offline and without the AI Assistant turned on.
class AiGuide {
  AiGuide._();

  static Future<GuideResult> show(
    BuildContext context, {
    required List<GuideStep> steps,
    List<String> questions = const [],
  }) async {
    final result = await showGeneralDialog<GuideResult>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => _GuideView(steps: steps, questions: questions),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    return result ?? const GuideResult(completed: false);
  }

  /// A single one-time tip.
  static Future<void> tip(
    BuildContext context, {
    required String text,
    GlobalKey? target,
  }) async {
    await show(
      context,
      steps: [GuideStep(kind: GuideKind.tip, text: text, target: target)],
    );
  }
}

class _GuideView extends StatefulWidget {
  const _GuideView({required this.steps, required this.questions});

  final List<GuideStep> steps;
  final List<String> questions;

  @override
  State<_GuideView> createState() => _GuideViewState();
}

class _GuideViewState extends State<_GuideView>
    with TickerProviderStateMixin {
  int _index = 0;

  /// Where the current step's target is on screen. Measured after a frame
  /// is drawn (never during layout), then the card is shown.
  Rect? _target;
  bool _measured = false;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  GuideStep get _step => widget.steps[_index];

  /// Numbered steps: every stop plus the closing "ask" step.
  int get _numbered => widget.steps
      .where((s) => s.kind == GuideKind.stop || s.kind == GuideKind.ask)
      .length;

  int get _number => widget.steps
      .take(_index + 1)
      .where((s) => s.kind == GuideKind.stop || s.kind == GuideKind.ask)
      .length;

  /// Measures the target again on every frame while the guide is open,
  /// so the circle follows it when the page under the guide still moves:
  /// a scroll or fling that was going on when the guide opened, a page
  /// that is still sliding in, or photos and reviews loading above the
  /// target and pushing it down. Measuring only once left the circle at
  /// the old spot.
  late final Ticker _tracker = createTicker((_) => _track());

  @override
  void initState() {
    super.initState();
    _measureAfterFrame();
    _tracker.start();
  }

  void _track() {
    if (!mounted || !_measured) return;
    final rect = _targetRect();
    if (_sameRect(rect, _target)) return;
    setState(() => _target = rect);
  }

  /// Equal within half a pixel (no rebuilds for rounding noise).
  static bool _sameRect(Rect? a, Rect? b) {
    if (a == null || b == null) return a == b;
    return (a.left - b.left).abs() < 0.5 &&
        (a.top - b.top).abs() < 0.5 &&
        (a.width - b.width).abs() < 0.5 &&
        (a.height - b.height).abs() < 0.5;
  }

  /// Measures the target once the current frame is laid out.
  void _measureAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _target = _targetRect();
        _measured = true;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _tracker.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _close(GuideResult result) => Navigator.of(context).pop(result);

  void _next() {
    if (_index < widget.steps.length - 1) {
      setState(() {
        _index++;
        _measured = false;
      });
      _measureAfterFrame();
    } else {
      _close(const GuideResult(completed: true));
    }
  }

  /// The target's rectangle on screen, if it is showing right now. Only
  /// called after a frame, when reading another widget's size is allowed.
  Rect? _targetRect() {
    // The guide covers the whole screen, so screen coordinates match.
    final object = _step.target?.currentContext?.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize) {
      return null;
    }
    final rect = object.localToGlobal(Offset.zero) & object.size;
    // Only small widgets that are actually on screen get a highlight. A
    // hidden widget (zero size), one off screen, or a key that ended up on
    // a full-screen layer would put the card outside the screen, where it
    // cannot be tapped and the tour seems frozen.
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    if (rect.isEmpty || !screen.overlaps(rect)) return null;
    if (rect.width * rect.height > screen.width * screen.height * 0.25) {
      return null;
    }
    return rect;
  }

  /// The highlight around [target]: a circle for round-ish widgets (tabs,
  /// the + button, the AI bubble), a rounded box for wide ones (buttons).
  static RRect? _hole(Rect? target) {
    if (target == null) return null;
    final wide = target.width > target.height * 1.6;
    if (wide) {
      return RRect.fromRectAndRadius(
        target.inflate(6),
        const Radius.circular(18),
      );
    }
    final circle = Rect.fromCircle(
      center: target.center,
      radius: math.max(target.width, target.height) / 2 + 8,
    );
    return RRect.fromRectAndRadius(circle, Radius.circular(circle.width / 2));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(const GuideResult(completed: false));
      },
      child: Builder(
        builder: (context) {
          final screen = MediaQuery.sizeOf(context);
          final hole = _measured ? _hole(_target) : null;
          return Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                // Dim layer with a round hole over the target
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {}, // taps outside the card do nothing
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, _) => CustomPaint(
                        painter: _SpotlightPainter(
                          hole: hole,
                          pulse: _pulse.isAnimating ? _pulse.value : null,
                          dim: _step.kind == GuideKind.tip && hole == null
                              ? 0.45
                              : 0.72,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_measured) _card(screen, hole),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _card(Size screen, RRect? hole) {
    const margin = 20.0;
    const gap = 18.0;
    final width = math.min(screen.width - margin * 2, 420.0);
    final left = (screen.width - width) / 2;

    // Card above the target when the target is in the lower half,
    // otherwise below it. No target: centred.
    double? top;
    double? bottom;
    _Arrow? arrow;
    if (hole == null) {
      top = screen.height * 0.3;
    } else if (hole.center.dy > screen.height / 2) {
      // Never above the status bar area.
      bottom = math.min(
        screen.height - hole.top + gap,
        screen.height * 0.7,
      );
      arrow = _Arrow.down;
    } else {
      // Room for the mascot peeking out, and never below the screen.
      top = math.min(hole.bottom + gap + 30, screen.height * 0.6);
      arrow = _Arrow.up;
    }
    final arrowX = hole == null
        ? null
        : (hole.center.dx - left).clamp(28.0, width - 28.0).toDouble();

    return Positioned(
      left: left,
      width: width,
      top: top,
      bottom: bottom,
      child: _GuideCard(
        key: ValueKey(_index),
        step: _step,
        stepLabel: _step.kind == GuideKind.stop || _step.kind == GuideKind.ask
            ? '$_number OF $_numbered'
            : null,
        arrow: arrow,
        arrowX: arrowX,
        questions: widget.questions,
        onNext: _next,
        onSkip: () => _close(const GuideResult(completed: false)),
        onQuestion: (i) => _close(GuideResult(completed: true, question: i)),
      ),
    );
  }
}

enum _Arrow { up, down }

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    super.key,
    required this.step,
    required this.stepLabel,
    required this.arrow,
    required this.arrowX,
    required this.questions,
    required this.onNext,
    required this.onSkip,
    required this.onQuestion,
  });

  final GuideStep step;
  final String? stepLabel;
  final _Arrow? arrow;
  final double? arrowX;
  final List<String> questions;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final ValueChanged<int> onQuestion;

  static const _ink = Color(0xFF143D2B);
  static const _green = Color(0xFF227B4E);

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(
      fontSize: Responsive.fontSize(context, 14.5),
      height: 1.5,
      color: const Color(0xFF22392E),
    );

    final (secondary, primary) = switch (step.kind) {
      GuideKind.greeting => ('Maybe later', 'Show me around'),
      GuideKind.stop => ('Skip tour', 'Next'),
      GuideKind.ask => (null, 'Finish'),
      GuideKind.tip => (null, 'Got it'),
    };

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 58),
                child: Row(
                  children: [
                    Text(
                      'EcoWell AI',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 13),
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    const Spacer(),
                    if (stepLabel != null)
                      Text(
                        stepLabel!,
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 11),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          color: const Color(0xFF2E8B57),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text.rich(_rich(step.text, body)),
              if (step.kind == GuideKind.ask && questions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < questions.length; i++)
                      ActionChip(
                        label: Text(questions[i]),
                        onPressed: () => onQuestion(i),
                        backgroundColor: const Color(0xFFF1FAF5),
                        side: const BorderSide(color: Color(0xFFBFE3CF)),
                        labelStyle: TextStyle(
                          fontSize: Responsive.fontSize(context, 13),
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1F6B45),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  if (secondary != null)
                    TextButton(
                      onPressed: onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF6B8378),
                      ),
                      child: Text(secondary),
                    ),
                  const Spacer(),
                  // The app theme makes filled buttons full width; in a row
                  // they need a normal minimum size or nothing can lay out.
                  step.kind == GuideKind.tip
                      ? FilledButton.tonal(
                          onPressed: onNext,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(88, 44),
                          ),
                          child: Text(primary),
                        )
                      : FilledButton(
                          onPressed: onNext,
                          style: FilledButton.styleFrom(
                            backgroundColor: _green,
                            minimumSize: const Size(88, 44),
                          ),
                          child: Text(primary),
                        ),
                ],
              ),
            ],
          ),
        ),
        // Pointer towards the highlighted widget
        if (arrow != null && arrowX != null)
          Positioned(
            left: arrowX! - 9,
            top: arrow == _Arrow.up ? -8 : null,
            bottom: arrow == _Arrow.down ? -8 : null,
            child: Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        // EcoWell AI mascot peeking over the card
        Positioned(
          left: 14,
          top: -44,
          child: ExcludeSemantics(
            child: Image.asset(
              AiAssets.icon,
              width: 58,
              height: 58,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ],
    );
  }

  /// Turns `**bold**` parts of [text] into bold spans.
  static TextSpan _rich(String text, TextStyle style) {
    final parts = text.split('**');
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? const TextStyle(fontWeight: FontWeight.w800)
                : null,
          ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({required this.hole, required this.pulse, required this.dim});

  final RRect? hole;

  /// 0 → 1 while the ring grows and fades; null when animations are off.
  final double? pulse;
  final double dim;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()
      ..color = const Color(0xFF061C14).withValues(alpha: dim);
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, shade);
      return;
    }
    final cut = Path()..addRRect(h);
    canvas.drawPath(Path.combine(PathOperation.difference, full, cut), shade);

    const mint = Color(0xFF8DE2C8);
    canvas.drawRRect(
      h,
      Paint()
        ..color = mint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    final t = pulse;
    if (t != null) {
      // The ring grows by up to 14 px on each side and fades out.
      canvas.drawRRect(
        h.inflate(14 * t),
        Paint()
          ..color = mint.withValues(alpha: 0.9 * (1 - t))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.pulse != pulse || old.dim != dim;
}
