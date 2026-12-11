import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../ai/data/ai_consent_repository.dart';
import '../../ai/presentation/ai_assets.dart';
import '../../auth/data/consent_repository.dart';

/// Questions offered at the end of the EcoWell AI tour.
const appHelpQuestions = [
  'How do I check in?',
  'What is the Quiet Score?',
  'How is my score calculated?',
];

/// Built-in answers, used when the AI Assistant (Consent B) is off.
const _appHelpAnswers = [
  'Open a place on the **Map** and tap **Check in**. If you are already '
      'there, your visit starts. If not, you get directions first. You '
      'answer 4 quick questions when you arrive and the same 4 when you '
      'leave.',
  'The **Quiet Score** shows how quiet a place usually is, from 1 to 5. It '
      'is the average of the ratings from people who visited. Higher means '
      'calmer.',
  'Each of the 4 questions is scored from 0 to 4, so your total is 0 to '
      '16, and lower means less stress. Your **Stress Reduction Score** is '
      'your total before the visit minus your total after it. A higher '
      'score means you felt calmer after the visit.',
];

/// Answers one of [appHelpQuestions]. With the AI Assistant on, the real
/// chat opens with the question; with it off, a built-in answer shows,
/// with a way to turn the assistant on.
Future<void> openAppHelp(
  BuildContext context,
  WidgetRef ref,
  int question,
) async {
  var aiOn = false;
  try {
    aiOn = await ref.read(aiConsentRepositoryProvider).isGiven();
  } catch (e) {
    logDebug('AI consent check failed: $e');
  }
  if (!context.mounted) return;

  if (aiOn) {
    await context.push('/ai', extra: appHelpQuestions[question]);
    return;
  }

  final askAi = await showEcoSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QuickAnswerSheet(initial: question),
  );
  if (askAi != null && context.mounted) {
    await context.push('/ai', extra: appHelpQuestions[askAi]);
  }
}

class _QuickAnswerSheet extends ConsumerStatefulWidget {
  const _QuickAnswerSheet({required this.initial});

  final int initial;

  @override
  ConsumerState<_QuickAnswerSheet> createState() => _QuickAnswerSheetState();
}

class _QuickAnswerSheetState extends ConsumerState<_QuickAnswerSheet> {
  late int _question = widget.initial;
  bool _saving = false;

  /// Turns the AI Assistant on, then closes with the question so the chat
  /// opens with it.
  Future<void> _turnOn() async {
    setState(() => _saving = true);
    try {
      await ref.read(aiConsentRepositoryProvider).set(allowed: true);
      ref
        ..invalidate(aiConsentProvider)
        ..invalidate(consentStateProvider);
      if (mounted) Navigator.of(context).pop(_question);
    } catch (e) {
      logDebug('Could not save AI consent: $e');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final body = TextStyle(
      fontSize: Responsive.fontSize(context, 14.5),
      height: 1.55,
      color: eco.textPrimary,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'QUICK ANSWER',
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 12),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          color: eco.accent,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        appHelpQuestions[_question],
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 20),
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Image.asset(AiAssets.icon, width: 64, height: 64),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text.rich(_bold(_appHelpAnswers[_question], body)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < appHelpQuestions.length; i++)
                  if (i != _question)
                    ActionChip(
                      label: Text(appHelpQuestions[i]),
                      onPressed: () => setState(() => _question = i),
                    ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: eco.accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: eco.accent.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The AI Assistant is off',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 14),
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Turn it on to ask me anything. Your messages are only '
                    'sent to Google Gemini if you allow it.',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 13),
                      height: 1.45,
                      color: eco.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      // Normal size: the app theme makes filled buttons
                      // full width, which cannot fit in a row.
                      FilledButton(
                        onPressed: _saving ? null : _turnOn,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(88, 44),
                        ),
                        child: Text(_saving ? 'Saving…' : 'Turn on'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Not now'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static TextSpan _bold(String text, TextStyle style) {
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
