import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/ai/domain/ai_safety.dart';
import 'eco_sheet.dart';

/// Crisis and support hotlines, each a tap-to-call button. Shown after a
/// visit with high stress, in Settings ("Need help now") and on Profile.
class CrisisContactsCard extends StatelessWidget {
  const CrisisContactsCard({
    super.key,
    this.title = 'Need to talk to someone?',
    this.message =
        'If you feel overwhelmed or unsafe, you can call these lines any '
        'time. They are free and confidential.',
  });

  final String title;
  final String message;

  static Future<void> call(BuildContext context, String phone) async {
    final ok = await launchUrl(Uri(scheme: 'tel', path: phone));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Please dial $phone.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.support_agent, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(message),
            const SizedBox(height: 4),
            for (final r in AiSafety.crisisResources)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.call),
                title: Text(r.label),
                subtitle: Text(r.phone),
                onTap: () => call(context, r.phone),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the contacts in a bottom sheet (Settings and Profile entries).
Future<void> showCrisisContactsSheet(BuildContext context) {
  return showEcoSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: CrisisContactsCard(title: 'Need help now?'),
      ),
    ),
  );
}
