import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config.dart';
import '../../../core/deep_links.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/glow_badge.dart';
import '../../home/data/greeting_welcome_storage.dart';
import '../../home/data/profile_providers.dart';

/// The logo-glow look shared by the transition screen and the login screen
/// while Google sign-in finishes, so the two blend into one.
class SignInTransitionView extends StatelessWidget {
  const SignInTransitionView({
    super.key,
    this.label,
    required this.title,
    required this.subtitle,
  });

  /// Small green line above the title, e.g. "GOOD EVENING".
  final String? label;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final size = MediaQuery.sizeOf(context);
    final badge = (size.height * 0.18).clamp(110.0, 150.0);

    return ColoredBox(
      color: eco.surface,
      child: OrganicBackgroundCircles(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlowBadge(
                    image: 'assets/onboarding/badge_welcome.png',
                    color: const Color(0xFF38B289),
                    size: badge,
                  ),
                  SizedBox(height: Responsive.size(context, 38)),
                  // The text cross-fades when it changes.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: Column(
                      key: ValueKey('$label|$title'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (label != null) ...[
                          Text(
                            label!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 13),
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: const Color(0xFF2E8B57),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 26),
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            color: eco.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 14.5),
                            height: 1.5,
                            color: eco.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const _LoadingDots(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown right after logging in, signing up, or Google sign-in: "Signing
/// in…", then a welcome with the user's name once the profile has loaded,
/// then Home (or Complete Profile, or a shared link waiting from before).
class SignInTransitionScreen extends ConsumerStatefulWidget {
  const SignInTransitionScreen({super.key});

  @override
  ConsumerState<SignInTransitionScreen> createState() =>
      _SignInTransitionScreenState();
}

class _SignInTransitionScreenState
    extends ConsumerState<SignInTransitionScreen> {
  /// The welcome stays at least this long so it never just flashes.
  static const _minSigningIn = Duration(milliseconds: 600);
  static const _welcomeFor = Duration(milliseconds: 1000);

  /// Past this, go on even if the profile has not loaded.
  static const _maxWait = Duration(seconds: 8);

  /// A profile created this recently is a new account.
  static const _newAccountWindow = Duration(minutes: 10);

  final _opened = DateTime.now();
  Timer? _giveUp;
  bool _started = false;

  String? _label;
  String _title = 'Signing in…';
  String _subtitle = 'Getting your EcoWell ready';

  @override
  void initState() {
    super.initState();
    _giveUp = Timer(_maxWait, () => _onProfile(null));
    // The profile may already be loaded; listen() below only sees changes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(profileProvider);
      if (!current.isLoading) _onProfile(current.value);
    });
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  Future<void> _onProfile(Map<String, dynamic>? profile) async {
    if (_started || !mounted) return;
    _started = true;
    _giveUp?.cancel();

    // Decide only on a real profile; the stand-in has no birthdate,
    // consent or creation date.
    final real =
        profile != null && !isFallbackProfile(profile) ? profile : null;

    final left = _minSigningIn - DateTime.now().difference(_opened);
    if (left > Duration.zero) await Future<void>.delayed(left);
    if (!mounted) return;

    final first = _firstName(profile);
    final mustComplete = real != null && needsCompleteProfile(real);
    final isNew = _isNewAccount(real);
    if (isNew) {
      // Home's spoken greeting then says "Welcome to EcoWell", the same as
      // after an email sign-up (Google sign-ups land here instead).
      final uid = supabase.auth.currentUser?.id ?? '';
      await GreetingWelcomeStorage.markPending(uid);
      if (!mounted) return;
    }
    if (isNew) {
      setState(() {
        _label = 'YOUR ACCOUNT IS READY';
        _title = first.isEmpty
            ? 'Welcome to EcoWell!'
            : 'Welcome to EcoWell, $first!';
        // New Google users go to Complete Profile next.
        _subtitle = !mustComplete
            ? "Let's find calm places near you."
            : real['birthdate'] == null
            ? 'One more step: add your birthdate.'
            : 'One more step: finish your profile.';
      });
    } else {
      setState(() {
        _label = _greeting();
        _title = first.isEmpty ? 'Welcome back!' : 'Welcome back, $first!';
        _subtitle = 'Getting your EcoWell ready';
      });
    }
    await Future<void>.delayed(_welcomeFor);
    if (!mounted) return;

    if (mustComplete) {
      context.go('/complete-profile', extra: real['birthdate'] == null);
      return;
    }
    final link = ref.read(pendingDeepLinkProvider.notifier).consume();
    context.go(link ?? '/home');
  }

  static String _firstName(Map<String, dynamic>? profile) {
    final full = (profile?['full_name'] as String?)?.trim() ?? '';
    return full.isEmpty ? '' : full.split(RegExp(r'\s+')).first;
  }

  /// The sign-in account's own creation date decides (Supabase always has
  /// it, for Google too); the profile's date is the backup.
  static bool _isNewAccount(Map<String, dynamic>? profile) {
    final raw = supabase.auth.currentUser?.createdAt ?? profile?['created_at'];
    if (raw is! String) return false;
    final created = DateTime.tryParse(raw);
    if (created == null) return false;
    return DateTime.now().toUtc().difference(created.toUtc()).abs() <=
        _newAccountWindow;
  }

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'GOOD MORNING';
    if (h < 18) return 'GOOD AFTERNOON';
    return 'GOOD EVENING';
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the profile loading while this screen is open.
    ref.watch(profileProvider);
    ref.listen<AsyncValue<Map<String, dynamic>>>(profileProvider, (_, next) {
      if (!next.isLoading) _onProfile(next.value);
    });

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SignInTransitionView(
          label: _label,
          title: _title,
          subtitle: _subtitle,
        ),
      ),
    );
  }
}

/// Three dots that fade in turn.
class _LoadingDots extends StatefulWidget {
  const _LoadingDots();

  @override
  State<_LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<_LoadingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF38B289).withValues(
                    alpha: _dotAlpha((_c.value - i * 0.17) % 1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Bright in the middle of each dot's turn, dim otherwise.
  static double _dotAlpha(double t) {
    final d = (t - 0.4).abs();
    return d < 0.4 ? 1 - d / 0.4 * 0.75 : 0.25;
  }
}
