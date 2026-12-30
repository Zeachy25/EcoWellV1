import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';
import '../domain/place_rating.dart';

/// "How calming is this place?" in the post screen, for a location that is
/// not a registered green space. One question at a time in the same card,
/// so the screen does not get longer; then one line with the answers.
class PlaceRatingCard extends StatelessWidget {
  const PlaceRatingCard({
    super.key,
    required this.rating,
    required this.enabled,
    required this.onChanged,
  });

  /// Null until the first question is answered.
  final PlaceRating? rating;
  final bool enabled;

  /// The new answers, or null when the user taps Change.
  final ValueChanged<PlaceRating?> onChanged;

  @override
  Widget build(BuildContext context) {
    final r = rating;
    if (r != null && r.isComplete) return _done(context, r);
    if (r == null) {
      return _question(
        context,
        title: 'How calming is this place?',
        note: 'Tap one (optional)',
        step: '1 of 2',
        answers: [
          for (final a in CalmAnswer.values)
            (a.label, () => onChanged(PlaceRating(calm: a))),
        ],
      );
    }
    return _question(
      context,
      title: 'How quiet was it?',
      note: 'You said: ${r.calm.label}',
      step: '2 of 2',
      answers: [
        for (final level in quietAnswerLevels)
          (
            quietAnswerLabel(level),
            () => onChanged(PlaceRating(calm: r.calm, quiet: level)),
          ),
      ],
      onBack: () => onChanged(null),
    );
  }

  Widget _question(
    BuildContext context, {
    required String title,
    required String note,
    required String step,
    required List<(String, VoidCallback)> answers,
    VoidCallback? onBack,
  }) {
    final eco = context.eco;
    final muted = TextStyle(fontSize: 12.5, color: eco.textSecondary);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: eco.greenInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(step, style: muted.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 2),
          if (onBack == null)
            Text(note, style: muted)
          else
            InkWell(
              onTap: enabled ? onBack : null,
              child: Text.rich(
                TextSpan(
                  text: '$note · ',
                  children: [
                    TextSpan(
                      text: 'Change',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: eco.accent,
                      ),
                    ),
                  ],
                ),
                style: muted,
              ),
            ),
          const SizedBox(height: 10),
          // Two equal answers per row, so they fill the card on any screen;
          // a last one without a pair takes the whole row.
          for (var i = 0; i < answers.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _answerButton(context, answers[i])),
                if (i + 1 < answers.length) ...[
                  const SizedBox(width: 8),
                  Expanded(child: _answerButton(context, answers[i + 1])),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _answerButton(BuildContext context, (String, VoidCallback) answer) {
    final eco = context.eco;
    final (label, onTap) = answer;
    return OutlinedButton(
      onPressed: enabled ? onTap : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        foregroundColor: eco.textPrimary,
        side: BorderSide(color: eco.inputBorder),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }

  Widget _done(BuildContext context, PlaceRating r) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: eco.mintLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 22, color: eco.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your rating',
                  style: TextStyle(fontSize: 12, color: eco.textSecondary),
                ),
                Text(
                  r.summary,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: eco.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: enabled ? () => onChanged(null) : null,
            style: TextButton.styleFrom(foregroundColor: eco.accent),
            child: const Text(
              'Change',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
