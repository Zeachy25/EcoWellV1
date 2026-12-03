import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/glow_badge.dart';

/// Explains why EcoWell needs location, before the phone's own
/// permission popup. Pops `true` for "Continue", `false` otherwise.
class LocationIntroScreen extends StatelessWidget {
  const LocationIntroScreen({super.key});

  /// Shows the screen and returns whether the user chose to allow.
  static Future<bool> open(BuildContext context) async {
    final allow = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const LocationIntroScreen(),
      ),
    );
    return allow ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final size = MediaQuery.sizeOf(context);
    final badge = (size.height * 0.18).clamp(110.0, 160.0);

    return Scaffold(
      backgroundColor: eco.surface,
      body: OrganicBackgroundCircles(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: Responsive.size(context, 26),
            ),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        SizedBox(height: Responsive.size(context, 40)),
                        GlowBadge(
                          image: 'assets/onboarding/badge_location.png',
                          color: const Color(0xFF2EC4B6),
                          size: badge,
                        ),
                        SizedBox(height: Responsive.size(context, 30)),
                        Text(
                          'Location and check-ins',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 26),
                            fontWeight: FontWeight.w800,
                            color: eco.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "Here's how EcoWell uses your location:",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 14),
                            color: eco.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const _Reason(
                          icon: Icons.place_outlined,
                          title: 'Find places near you',
                          text:
                              'Show green spaces on the Map and give you '
                              'directions.',
                        ),
                        const _Reason(
                          icon: Icons.notifications_none,
                          title: 'Start your check-in',
                          text:
                              'Notice when you arrive at a green space. A '
                              "small notification stays on while it's "
                              'watching.',
                        ),
                        const _Reason(
                          icon: Icons.verified_user_outlined,
                          title: 'Your privacy',
                          text:
                              "We don't keep a record of everywhere you go. "
                              "You can turn this off anytime in your phone's "
                              'settings.',
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  height: Responsive.size(context, 54),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(
                      'Continue',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 17),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Not now'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Reason extends StatelessWidget {
  const _Reason({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: eco.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: eco.accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 15),
                    fontWeight: FontWeight.w800,
                    color: eco.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 13.5),
                    height: 1.45,
                    color: eco.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
