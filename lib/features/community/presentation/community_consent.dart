import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/legal.dart';
import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../auth/data/consent_repository.dart';

/// Before posting, commenting, liking or adding to My Day: true when
/// Optional Consent A is on. Otherwise asks once with a short sheet, and
/// turns it on if the user agrees. The server refuses these actions
/// without Consent A too, so this is only the friendly front door.
Future<bool> ensureCommunityConsent(BuildContext context, WidgetRef ref) async {
  ConsentState? state;
  try {
    state = await ref.read(consentRepositoryProvider).load();
  } catch (e) {
    logDebug('Consent check failed: $e');
  }
  // Unknown (offline, or the SQL not run yet): let the server decide.
  if (state == null || state.community) return true;
  if (!context.mounted) return false;

  final turnOn = await showEcoSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _CommunityConsentSheet(),
  );
  if (turnOn != true) return false;
  try {
    await ref.read(consentRepositoryProvider).setCommunity(true);
    ref.invalidate(consentStateProvider);
    return true;
  } catch (e) {
    logDebug('Could not turn on Consent A: $e');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e, action: 'save'))),
      );
    }
    return false;
  }
}

class _CommunityConsentSheet extends StatefulWidget {
  const _CommunityConsentSheet();

  @override
  State<_CommunityConsentSheet> createState() => _CommunityConsentSheetState();
}

class _CommunityConsentSheetState extends State<_CommunityConsentSheet> {
  bool _allow = true;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: eco.mintLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.groups_outlined, color: eco.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Turn on Community sharing?',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                      Text(
                        'Optional Consent A',
                        style: TextStyle(
                          fontSize: 13,
                          color: eco.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'To post, comment, like or add to My Day, others need to be '
              'able to see it. You can still read the feed without this.',
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: eco.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: eco.surfaceMuted,
              borderRadius: BorderRadius.circular(16),
              child: SwitchListTile(
                value: _allow,
                onChanged: (v) => setState(() => _allow = v),
                title: Text(
                  kConsentAText,
                  style: TextStyle(fontSize: 13.5, color: eco.textPrimary),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'You can turn this off any time in Profile and Settings. Your '
              'posts are then hidden, not deleted.',
              style: TextStyle(fontSize: 12, color: eco.textSecondary),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: FilledButton(
                    onPressed: _allow
                        ? () => Navigator.pop(context, true)
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Turn on and continue'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}