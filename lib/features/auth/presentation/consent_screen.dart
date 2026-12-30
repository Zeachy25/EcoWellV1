import 'package:flutter/material.dart';

import '../../../core/constants/legal.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../data/consent_repository.dart';

/// "Privacy and Consent": the full Terms of Use and Privacy Policy with the
/// two optional consents (A and B) inside it and the required box at the
/// end. "I Agree" works only once the required box is ticked; A and B never
/// block it. Returns the choices on "I Agree", or null when closed.
///
/// Used at sign-up (ticking the checkbox opens it), by Google sign-up, and
/// once for existing users after the policy changes ([updated] shows a
/// short note on top, and [initial] fills in their current choices).
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({
    super.key,
    this.initial = const ConsentChoices(community: false, ai: false),
    this.updated = false,
  });

  final ConsentChoices initial;
  final bool updated;

  /// Opens the page full screen and waits for the answer.
  static Future<ConsentChoices?> open(
    BuildContext context, {
    ConsentChoices initial = const ConsentChoices(community: false, ai: false),
    bool updated = false,
  }) {
    return Navigator.of(context, rootNavigator: true).push<ConsentChoices>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ConsentScreen(initial: initial, updated: updated),
      ),
    );
  }

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  late bool _community = widget.initial.community;
  late bool _ai = widget.initial.ai;
  bool _required = false;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Scaffold(
      backgroundColor: eco.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Privacy and Consent',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              '$kPolicyTitle · Last updated: $kPolicyLastUpdated',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: eco.textSecondary),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: eco.cardBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: _required
                    ? () => Navigator.pop(
                        context,
                        ConsentChoices(community: _community, ai: _ai),
                      )
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'I Agree',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _required
                    ? 'Your choices will be saved to your profile.'
                    : 'Tick the required box at the end to continue.',
                style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          if (widget.updated) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: eco.mintLight,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, color: eco.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'We updated our Privacy Policy. Please read it and '
                      'confirm your choices. Your current choices are '
                      'already filled in.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: eco.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          for (final s in legalSectionsBeforeConsents) LegalSectionView(s),
          const _Heading('Optional Consents'),
          const _Paragraph(kOptionalConsentsIntro),
          const SizedBox(height: 4),
          ConsentTile(
            title: kConsentATitle,
            text: kConsentAText,
            tag: 'Optional',
            value: _community,
            onChanged: (v) => setState(() => _community = v),
          ),
          ConsentTile(
            title: kConsentBTitle,
            text: kConsentBText,
            tag: 'Optional',
            value: _ai,
            onChanged: (v) => setState(() => _ai = v),
          ),
          const SizedBox(height: 14),
          for (final s in legalSectionsAfterConsents) LegalSectionView(s),
          const _Heading('Consent'),
          ConsentTile(
            title: 'I have read and understood',
            text:
                'this Terms of Use and Privacy Policy. I voluntarily agree '
                'to the collection and processing of my personal data as '
                'described, including my location during visits and the '
                'location of photos I post.',
            tag: 'Required',
            value: _required,
            onChanged: (v) => setState(() => _required = v),
          ),
        ],
      ),
    );
  }
}

/// A checkbox card: title with an (Optional)/(Required) tag, then the text.
class ConsentTile extends StatelessWidget {
  const ConsentTile({
    super.key,
    required this.title,
    required this.text,
    required this.tag,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String text;
  final String tag;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final required = tag == 'Required';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: value ? eco.mintLight : eco.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: value ? AppColors.mintGreen : eco.cardBorder,
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: value,
                  onChanged: (v) => onChanged(v ?? false),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$title ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: '($tag)',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: required
                                  ? eco.errorText
                                  : eco.textSecondary,
                            ),
                          ),
                          TextSpan(
                            text: '\n$text',
                            style: TextStyle(
                              height: 1.5,
                              color: eco.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      style: TextStyle(fontSize: 13.5, color: eco.textPrimary),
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

/// One policy section: heading, paragraph, bullets.
class LegalSectionView extends StatelessWidget {
  const LegalSectionView(this.section, {super.key});

  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(section.title),
          if (section.body.isNotEmpty) _Paragraph(section.body),
          for (final b in section.bullets)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 10),
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: eco.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(child: _Paragraph(b, bottom: 0)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w800,
          color: context.eco.greenInk,
        ),
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text, {this.bottom = 8});

  final String text;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          height: 1.55,
          color: context.eco.textPrimary,
        ),
      ),
    );
  }
}
