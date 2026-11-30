import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import 'visit_scene.dart';

/// While the person is at the place: the time spent so far over the nature
/// scene, three small things to try and the breathing / grounding activities.
class VisitActiveView extends StatelessWidget {
  const VisitActiveView({
    super.key,
    required this.placeName,
    required this.elapsed,
    required this.onEnd,
    required this.onCancel,
  });

  final String placeName;

  /// Already formatted, e.g. "32:14".
  final String elapsed;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  static const _tips = [
    (Icons.air, 'Take a few slow, deep breaths.'),
    (Icons.visibility_outlined, 'Notice 5 things you see and 4 you hear.'),
    (Icons.phone_iphone, 'Put your phone away for a few minutes.'),
  ];

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              NatureScene(height: top + 300, sunAt: const Offset(0.82, 0.62)),
              ListView(
                padding: EdgeInsets.fromLTRB(16, top + 8, 16, 16),
                children: [
                  Semantics(
                    label: 'Time spent at $placeName: $elapsed',
                    child: ExcludeSemantics(
                      child: Column(
                        children: [
                          Text(
                            'You are at $placeName',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: eco.greenInk,
                            ),
                          ),
                          Text(
                            elapsed,
                            style: TextStyle(
                              fontSize: 64,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.5,
                              color: eco.greenInk,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            'time spent here',
                            style: TextStyle(color: eco.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 90),
                  FadeUp(
                    delay: const Duration(milliseconds: 150),
                    child: SceneCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Little things to try',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: eco.greenInk,
                            ),
                          ),
                          const SizedBox(height: 14),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (i, (icon, text)) in _tips.indexed) ...[
                                  if (i > 0) const SizedBox(width: 10),
                                  Expanded(
                                    child: FadeUp(
                                      delay: Duration(
                                        milliseconds: 250 + 80 * i,
                                      ),
                                      child: _TipTile(icon: icon, text: text),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      context.push('/activities/breathing'),
                                  icon: const Icon(Icons.air),
                                  label: const Text('Breathing'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      context.push('/activities/grounding'),
                                  icon: const Icon(Icons.spa_outlined),
                                  label: const Text('Grounding'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: onEnd,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: const Text('End visit'),
                ),
                TextButton(
                  onPressed: onCancel,
                  child: const Text('Cancel visit'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TipTile extends StatelessWidget {
  const _TipTile({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
      decoration: BoxDecoration(
        color: eco.mintLight,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(icon, color: eco.accent),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: eco.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
