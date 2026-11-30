import 'package:ecowell/core/theme.dart';
import 'package:ecowell/core/theme/eco_colors.dart';
import 'package:ecowell/features/onboarding/presentation/onboarding_screen.dart';
import 'package:ecowell/features/visit/domain/visit_models.dart';
import 'package:ecowell/features/visit/presentation/visit_result_view.dart';
import 'package:ecowell/shared/widgets/async_ui/app_skeletons.dart';
import 'package:ecowell/shared/widgets/offline_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds screens and widgets that do not need Supabase under both themes,
/// so a theme colour read in the wrong place (or a missing colour) fails
/// here instead of on the phone.
void main() {
  // A phone-sized screen (the default 800x600 test view is landscape).
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home, ThemeMode mode) => MaterialApp(
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: mode,
    home: home,
  );

  const sampleResult = VisitResult(
    preScore: 10,
    postScore: 7,
    stressReductionScore: 3,
    streakCount: 2,
    longestStreak: 5,
  );

  final cases = <String, Widget>{
    'onboarding': const OnboardingScreen(),
    'offline strip': const Scaffold(body: OfflineStrip()),
    'visit result': Scaffold(
      body: VisitResultView(
        result: sampleResult,
        pendingSync: false,
        onContinue: () {},
      ),
    ),
    'visit result with AI summary': Scaffold(
      body: VisitResultView(
        result: sampleResult,
        pendingSync: false,
        aiSummary: 'Sample summary',
        onContinue: () {},
      ),
    ),
    'visit result with AI summary loading': Scaffold(
      body: VisitResultView(
        result: sampleResult,
        pendingSync: false,
        aiSummaryLoading: true,
        onContinue: () {},
      ),
    ),
    'dashboard skeleton': const Scaffold(body: DashboardSkeleton()),
    'place card skeleton': const Scaffold(body: PlaceCardSkeleton()),
    'post card skeleton': const Scaffold(body: PostCardSkeleton()),
  };

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final entry in cases.entries) {
      testWidgets('${entry.key} builds in ${mode.name} mode', (tester) async {
        phone(tester);
        await tester.pumpWidget(app(entry.value, mode));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('onboarding page follows the theme surface', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(const OnboardingScreen(), ThemeMode.dark));
    await tester.pump(const Duration(milliseconds: 300));
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, EcoColors.dark.surface);
  });
}