import 'package:flutter/material.dart';

import '../../../core/constants/legal.dart';
import '../../../core/theme/eco_colors.dart';
import 'consent_screen.dart';

/// The Terms of Use and Privacy Policy to read (Settings, links). The
/// choices themselves are made on the Privacy and Consent page and in
/// Settings.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Scaffold(
      appBar: AppBar(title: const Text('Terms & Privacy')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            kPolicyTitle,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: eco.greenInk,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Last updated: $kPolicyLastUpdated · Version $kConsentVersion',
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
          const SizedBox(height: 18),
          for (final s in legalSections) LegalSectionView(s),
        ],
      ),
    );
  }
}
