import 'package:flutter/material.dart';

import '../../../core/constants/pss4.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import 'visit_scene.dart';

/// Shows the 4 PSS-4 questions one at a time over the nature scene, then
/// calls onSubmit with the four answers (0-4 each).
///
/// The questions, answer options and scoring are unchanged; only the look is.
class PssQuestionnaire extends StatefulWidget {
  const PssQuestionnaire({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.intro,
    required this.submitLabel,
    required this.onSubmit,
    this.evening = false,
    this.busy = false,
  });

  /// "Before your visit" / "After your visit".
  final String eyebrow;
  final String title;

  /// Shown under the first question only.
  final String intro;
  final String submitLabel;
  final ValueChanged<List<int>> onSubmit;

  /// Warmer evening sky, for the questions after the visit.
  final bool evening;
  final bool busy;

  @override
  State<PssQuestionnaire> createState() => _PssQuestionnaireState();
}

class _PssQuestionnaireState extends State<PssQuestionnaire> {
  final List<int?> _answers = List<int?>.filled(pss4Questions.length, null);
  int _i = 0;

  /// +1 when moving forward, -1 when going back (slide direction).
  int _direction = 1;

  bool get _isLast => _i == pss4Questions.length - 1;

  void _next() {
    if (_isLast) {
      widget.onSubmit(_answers.map((a) => a!).toList());
    } else {
      setState(() {
        _direction = 1;
        _i++;
      });
    }
  }

  void _back() => setState(() {
    _direction = -1;
    _i--;
  });

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final selected = _answers[_i];
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Stack(
      children: [
        NatureScene(height: top + 200, evening: widget.evening),
        Column(
          children: [
            SizedBox(height: top),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SceneEyebrow(widget.eyebrow, color: eco.greenInk),
                        const SizedBox(height: 2),
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: eco.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 96), // the sun
                ],
              ),
            ),
            const SizedBox(height: 40),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SceneCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LeafProgress(current: _i + 1, total: pss4Questions.length),
                      const SizedBox(height: 14),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) {
                          final incoming = child.key == ValueKey(_i);
                          final dx = (incoming ? 0.12 : -0.12) * _direction;
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween(
                                begin: Offset(dx, 0),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topLeft,
                          children: [...previous, ?current],
                        ),
                        child: _Question(
                          key: ValueKey(_i),
                          index: _i,
                          intro: _i == 0 ? widget.intro : null,
                          selected: selected,
                          enabled: !widget.busy,
                          onSelect: (v) => setState(() => _answers[_i] = v),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: Row(
                  children: [
                    if (_i > 0) ...[
                      OutlinedButton(
                        onPressed: widget.busy ? null : _back,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(96, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text('Back'),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: (selected == null || widget.busy)
                            ? null
                            : _next,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: widget.busy
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_isLast ? widget.submitLabel : 'Next'),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.arrow_forward, size: 20),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One question with its five answers.
class _Question extends StatelessWidget {
  const _Question({
    super.key,
    required this.index,
    required this.selected,
    required this.enabled,
    required this.onSelect,
    this.intro,
  });

  final int index;
  final String? intro;
  final int? selected;
  final bool enabled;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Question ${index + 1} of ${pss4Questions.length}',
          style: TextStyle(fontSize: 13, color: eco.textSecondary),
        ),
        const SizedBox(height: 6),
        Text(
          pss4Questions[index],
          style: TextStyle(
            fontSize: 21,
            height: 1.35,
            fontWeight: FontWeight.w800,
            color: eco.greenInk,
          ),
        ),
        if (intro != null) ...[
          const SizedBox(height: 8),
          Text(
            intro!,
            style: TextStyle(height: 1.4, color: eco.textSecondary),
          ),
        ],
        const SizedBox(height: 14),
        for (var v = 0; v < pssOptions.length; v++)
          FadeUp(
            delay: Duration(milliseconds: 60 * v),
            child: _AnswerRow(
              label: pssOptions[v],
              selected: selected == v,
              last: v == pssOptions.length - 1,
              onTap: enabled ? () => onSelect(v) : null,
            ),
          ),
      ],
    );
  }
}

class _AnswerRow extends StatelessWidget {
  const _AnswerRow({
    required this.label,
    required this.selected,
    required this.last,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? eco.mintLight : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: selected || last
                  ? null
                  : Border(bottom: BorderSide(color: eco.cardBorder)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: eco.textPrimary,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? eco.accent : eco.cardBorder,
                      width: 2,
                    ),
                  ),
                  child: Center(
                    child: AnimatedScale(
                      scale: selected ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: eco.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
