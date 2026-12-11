import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config.dart';
import '../../../core/deep_links.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/ecowell_logo.dart';
import '../../onboarding/data/onboarding_storage.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;

  /// Already signed in: a short splash, straight to Home. First launch or
  /// signed out: the full logo animation.
  final bool _signedIn = supabase.auth.currentSession != null;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _signedIn ? 600 : 1600),
    );
    _scaleAnim = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutBack),
    );
    _fadeAnim = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeIn));
    _animController.forward();

    _route();
  }

  /// Logged in -> Home. New user -> Onboarding. Returning user -> Login.
  Future<void> _route() async {
    await Future<void>.delayed(
      Duration(milliseconds: _signedIn ? 800 : 2200),
    );
    final seenOnboarding = await OnboardingStorage.isSeen();
    if (!mounted) return;

    if (supabase.auth.currentSession != null) {
      context.go(
        ref.read(pendingDeepLinkProvider.notifier).consume() ?? '/home',
      );
    } else if (!seenOnboarding) {
      context.go('/onboarding');
    } else {
      context.go('/login');
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.eco.background,
      body: OrganicBackgroundCircles(
        child: Center(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: ScaleTransition(
              scale: _scaleAnim,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: Responsive.size(context, 110),
                    height: Responsive.size(context, 110),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF38B289), Color(0xFF143D2B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.forestMid.withValues(alpha: 0.25),
                          blurRadius: Responsive.size(context, 28),
                          offset: Offset(0, Responsive.size(context, 10)),
                        ),
                      ],
                    ),
                    child: Center(
                      child: EcoWellLeafIcon(
                        size: Responsive.size(context, 54),
                        color: Colors.white,
                      ),
                    ),
                  ),
                  SizedBox(height: Responsive.size(context, 24)),
                  Text(
                    'EcoWell',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 36),
                      fontWeight: FontWeight.w800,
                      fontFamily: 'serif',
                      color: context.eco.greenInk,
                      letterSpacing: 0.5,
                    ),
                  ),
                  SizedBox(height: Responsive.size(context, 8)),
                  Text(
                    'Find calm in nature',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 14),
                      fontWeight: FontWeight.w500,
                      color: context.eco.textSecondary,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
