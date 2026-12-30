import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/activities/domain/activity_models.dart';
import '../features/activities/presentation/activity_list_screen.dart';
import '../features/activities/presentation/activity_runner_screen.dart';
import '../features/ai/presentation/ai_chat_screen.dart';
import '../features/auth/presentation/change_password_screen.dart';
import '../features/auth/presentation/complete_profile_screen.dart';
import '../features/auth/presentation/forgot_password_screen.dart';
import '../features/auth/presentation/legal_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/register_screen.dart';
import '../features/auth/presentation/reset_code_screen.dart';
import '../features/auth/presentation/reset_password_screen.dart';
import '../features/auth/presentation/sign_in_transition_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/auth/presentation/verify_email_screen.dart';
import '../features/community/domain/follow_list_entry.dart';
import '../features/community/domain/post_attachment.dart';
import '../features/community/presentation/create_post_screen.dart';
import '../features/community/presentation/follow_list_screen.dart';
import '../features/community/presentation/post_detail_screen.dart';
import '../features/community/presentation/user_profile_screen.dart';
import '../features/dashboard/domain/dashboard_models.dart';
import '../features/dashboard/presentation/visit_detail_screen.dart';
import '../features/dashboard/presentation/visit_history_screen.dart';
import '../features/explore/domain/recommended_place.dart';
import '../features/explore/presentation/recommended_screen.dart';
import '../features/map/domain/green_space.dart';
import '../features/map/presentation/location_detail_screen.dart';
import '../features/navigation/presentation/navigation_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/runs/domain/run_models.dart';
import '../features/runs/presentation/record_run_screen.dart';
import '../features/runs/presentation/run_detail_screen.dart';
import '../features/runs/presentation/run_history_screen.dart';
import '../features/runs/presentation/run_playback_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/shell/presentation/main_shell.dart';
import '../features/stress/presentation/stress_check_screen.dart';
import '../features/stress/presentation/stress_history_screen.dart';
import '../features/visit/presentation/visit_flow_screen.dart';
import '../features/weather/presentation/weather_forecast_screen.dart';
import 'auth_flags.dart';
import 'config.dart';
import 'deep_links.dart';

/// Re-runs the router redirect whenever the login state changes.
/// Also notices the "password recovery" event (reset link opened).
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<AuthState> stream, this._ref) {
    _sub = stream.listen((data) {
      if (data.event == AuthChangeEvent.passwordRecovery) {
        _ref.read(passwordRecoveryProvider.notifier).start();
      }
      // Decide before notifying: the refresh may move the router to /home.
      final openLink =
          data.event == AuthChangeEvent.signedIn && _onSignInPageWithLink();
      notifyListeners();
      if (openLink) {
        final route = _ref.read(pendingDeepLinkProvider.notifier).consume();
        if (route != null) router?.go(route);
      }
    });
  }

  final Ref _ref;

  /// Set right after the router is created (it needs this object first).
  GoRouter? router;

  /// A shared post opened while signed out is kept in
  /// [pendingDeepLinkProvider] until the user logs in on one of the sign-in
  /// pages; then it opens. At app start the splash screen opens it instead
  /// (it reads the link itself), and the reset-password flow is never
  /// interrupted.
  bool _onSignInPageWithLink() {
    final r = router;
    if (r == null ||
        _ref.read(passwordRecoveryProvider) ||
        _ref.read(pendingDeepLinkProvider) == null) {
      return false;
    }
    final here = r.routerDelegate.currentConfiguration.uri.path;
    return here != '/reset-code' && _signedOutOnlyPages.contains(here);
  }

  late final StreamSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Pages that only make sense when signed out.
const _signedOutOnlyPages = {
  '/onboarding',
  '/login',
  '/register',
  '/forgot-password',
  '/verify-email',
  '/reset-code',
};

/// Where the router sends the user instead of [location], or null to stay.
/// [extra] is the object a screen was opened with.
@visibleForTesting
String? redirectFor({
  required String location,
  required Object? extra,
  required bool loggedIn,
  required bool passwordRecovery,
}) {
  final loc = location;

  // Reset-password flow takes priority over everything.
  if (passwordRecovery) {
    return loc == '/reset-password' ? null : '/reset-password';
  }

  if (loc == '/splash' || loc == '/legal') return null;

  final signedOutOnly = _signedOutOnlyPages.contains(loc);

  if (!loggedIn && !signedOutOnly) return '/login';
  // Just signed in on one of these pages: the welcome transition, which
  // then goes Home (or to Complete Profile). A pending shared-post link is
  // opened by GoRouterRefreshStream right after sign-in; the redirect itself
  // only decides, it changes nothing.
  if (loggedIn && signedOutOnly) return '/welcome';

  // The code screens need the email address passed in.
  if ((loc == '/verify-email' || loc == '/reset-code') && extra is! String) {
    return '/login';
  }

  // The visit and directions screens need a place; without one, go home.
  // (/location/:id loads its place by id, so it needs no guard.)
  if ((loc == '/visit' || loc == '/navigate') && extra is! GreenSpace) {
    return '/home';
  }
  if (loc == '/activity' && extra is! Activity) return '/home';
  return null;
}

/// The app's single router. Read it with `ref.read(routerProvider)`; it is
/// created once per ProviderContainer and lives as long as the app.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = GoRouterRefreshStream(supabase.auth.onAuthStateChange, ref);
  final router = _buildRouter(ref, refresh);
  refresh.router = router;
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

GoRouter _buildRouter(Ref ref, Listenable refresh) => GoRouter(
  initialLocation: '/splash',
  refreshListenable: refresh,
  redirect: (context, state) => redirectFor(
    location: state.matchedLocation,
    extra: state.extra,
    loggedIn: supabase.auth.currentSession != null,
    passwordRecovery: ref.read(passwordRecoveryProvider),
  ),
  routes: [
    GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
    // "Signing in…" / "Welcome back" right after logging in or signing up.
    GoRoute(
      path: '/welcome',
      builder: (_, _) => const SignInTransitionScreen(),
    ),
    GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
    GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
    GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
    GoRoute(
      path: '/forgot-password',
      builder: (_, _) => const ForgotPasswordScreen(),
    ),
    GoRoute(
      path: '/verify-email',
      builder: (_, state) => VerifyEmailScreen(email: state.extra! as String),
    ),
    GoRoute(
      path: '/reset-code',
      builder: (_, state) => ResetCodeScreen(email: state.extra! as String),
    ),
    GoRoute(
      path: '/reset-password',
      builder: (_, _) => const ResetPasswordScreen(),
    ),
    GoRoute(path: '/legal', builder: (_, _) => const LegalScreen()),
    GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
    GoRoute(
      path: '/change-password',
      builder: (_, _) => const ChangePasswordScreen(),
    ),
    GoRoute(
      path: '/complete-profile',
      builder: (_, state) =>
          CompleteProfileScreen(needsBirthdate: (state.extra as bool?) ?? true),
    ),
    // After login the user lands in the main app frame (Home tab first).
    GoRoute(path: '/home', builder: (_, _) => const MainShell()),
    // `extra` may carry a question to send right away (the app tour).
    GoRoute(
      path: '/ai',
      builder: (_, state) => AiChatScreen(
        initialMessage: switch (state.extra) {
          final String message => message,
          _ => null,
        },
      ),
    ),
    GoRoute(path: '/weather', builder: (_, _) => const WeatherForecastScreen()),
    GoRoute(
      path: '/stress-check',
      builder: (_, _) => const StressCheckScreen(),
    ),
    GoRoute(
      path: '/stress-history',
      builder: (_, _) => const StressHistoryScreen(),
    ),
    // "See all" for recommended green spaces (Home and Explore).
    GoRoute(
      path: '/recommended',
      // extra: the PlaceRanking to open on (the chip picked on Home).
      builder: (_, state) => RecommendedScreen(
        initialRanking: state.extra is PlaceRanking
            ? state.extra! as PlaceRanking
            : PlaceRanking.calming,
      ),
    ),
    GoRoute(
      path: '/location/:id',
      builder: (_, state) => switch (state.extra) {
        final GreenSpace space => LocationDetailScreen(space: space),
        _ => LocationByIdScreen(placeId: state.pathParameters['id'] ?? ''),
      },
    ),
    // `extra` may carry a visit or run to share (the share buttons).
    GoRoute(
      path: '/post/new',
      builder: (_, state) => CreatePostScreen(
        attachment: state.extra is PostAttachment
            ? state.extra! as PostAttachment
            : null,
      ),
    ),
    GoRoute(
      path: '/post/:id',
      builder: (_, state) =>
          PostDetailScreen(postId: state.pathParameters['id'] ?? ''),
    ),
    GoRoute(
      path: '/u/:id',
      builder: (_, state) =>
          UserProfileScreen(userId: state.pathParameters['id'] ?? ''),
    ),
    // Followers / Following of a user; ?tab=following opens the 2nd tab.
    GoRoute(
      path: '/u/:id/follows',
      builder: (_, state) => FollowListScreen(
        userId: state.pathParameters['id'] ?? '',
        name: state.extra is String ? state.extra! as String : '',
        initial: state.uri.queryParameters['tab'] == 'following'
            ? FollowListKind.following
            : FollowListKind.followers,
      ),
    ),
    GoRoute(path: '/run', builder: (_, _) => const RecordRunScreen()),
    GoRoute(path: '/runs', builder: (_, _) => const RunHistoryScreen()),
    // The run travels as `extra`; if it is lost (app restored from the
    // background), fall back to the history list.
    GoRoute(
      path: '/runs/detail',
      builder: (_, state) => switch (state.extra) {
        final RunRecord run => RunDetailScreen(record: run),
        _ => const RunHistoryScreen(),
      },
    ),
    GoRoute(
      path: '/runs/playback',
      builder: (_, state) => switch (state.extra) {
        final RunRecord run => RunPlaybackScreen(record: run),
        _ => const RunHistoryScreen(),
      },
    ),
    GoRoute(path: '/visits', builder: (_, _) => const VisitHistoryScreen()),
    GoRoute(
      path: '/visits/detail',
      builder: (_, state) => switch (state.extra) {
        final VisitRecord visit => VisitDetailScreen(visit: visit),
        _ => const VisitNotFoundScreen(),
      },
    ),
    GoRoute(
      path: '/activities/:type',
      builder: (_, state) => ActivityListScreen(
        type: state.pathParameters['type'] ?? 'breathing',
        reportResultToCaller: state.extra == true,
      ),
    ),
    GoRoute(
      path: '/activity',
      builder: (_, state) =>
          ActivityRunnerScreen(activity: state.extra! as Activity),
    ),
    GoRoute(
      path: '/navigate',
      builder: (_, state) => NavigationScreen(
        space: state.extra! as GreenSpace,
        manualCheckIn: state.uri.queryParameters['manualCheckIn'] == 'true',
      ),
    ),
    GoRoute(
      path: '/visit',
      builder: (_, state) => VisitFlowScreen(space: state.extra! as GreenSpace),
    ),
  ],
);