import 'package:ecowell/core/constants/pss4.dart';
import 'package:ecowell/features/dashboard/data/dashboard_repository.dart';
import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/visit/domain/stress_band.dart';
import 'package:ecowell/features/visit/domain/visit_models.dart';
import 'package:ecowell/features/visit/presentation/pss_questionnaire.dart';
import 'package:ecowell/features/visit/presentation/visit_active_view.dart';
import 'package:ecowell/features/visit/presentation/visit_complete_view.dart';
import 'package:ecowell/features/visit/presentation/visit_result_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _result = VisitResult(
  preScore: 9,
  postScore: 5,
  stressReductionScore: 4,
  streakCount: 5,
  longestStreak: 8,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dashboardProvider.overrideWith(
          (ref) async => DashboardData.fromJson({
            'streak_count': 5,
            'longest_streak': 8,
            'total_visits': 5,
            'distinct_places': 1,
            'recent': <Object>[],
          }),
        ),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('questions keep the same wording, answers and order', (
    tester,
  ) async {
    List<int>? sent;
    await _pump(
      tester,
      PssQuestionnaire(
        eyebrow: "You're here",
        title: 'You made it to Mini Forest!',
        intro: 'Answer 4 quick questions.',
        submitLabel: 'Continue',
        onSubmit: (a) => sent = a,
      ),
    );

    for (var q = 0; q < pss4Questions.length; q++) {
      expect(find.text(pss4Questions[q]), findsOneWidget);
      for (final option in pssOptions) {
        expect(find.text(option), findsOneWidget);
      }
      await tester.tap(find.text(pssOptions[q]));
      await tester.pump();
      await tester.tap(find.text(q == 3 ? 'Continue' : 'Next'));
      await tester.pumpAndSettle();
    }

    expect(sent, [0, 1, 2, 3]);
  });

  testWidgets('the visit puts the exercises first, score without "of 16"', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    var ended = false;
    await _pump(
      tester,
      // The breathing circle repeats forever; with less motion it is still,
      // so the test can settle.
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: VisitActiveView(
            placeName: 'Mini Forest',
            elapsed: '12:30',
            preScore: 10,
            onEnd: () => ended = true,
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.text('Breathing'), findsOneWidget);
    expect(find.text('Grounding'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Your stress score: 10, Moderate stress'),
      findsOneWidget,
    );
    expect(find.textContaining('of 16'), findsNothing);
    expect(find.text('12:30'), findsOneWidget);
    await tester.tap(find.text('End visit'));
    expect(ended, isTrue);
  });

  testWidgets('result shows the score, its band and before / after', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    var continued = false;
    await _pump(
      tester,
      VisitResultView(result: _result, onContinue: () => continued = true),
    );

    expect(find.text('+4'), findsOneWidget);
    expect(find.text('points calmer'), findsOneWidget);
    expect(find.text('Moderate improvement'), findsOneWidget);
    expect(
      find.bySemanticsLabel('When you arrived: 9, Moderate stress'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('When you left: 5, Low stress'),
      findsOneWidget,
    );
    expect(find.textContaining('dropped by 4 points'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    expect(continued, isTrue);
  });

  testWidgets('a rise in stress is worded gently and offers support', (
    tester,
  ) async {
    await _pump(
      tester,
      VisitResultView(
        result: const VisitResult(
          preScore: 8,
          postScore: 13,
          stressReductionScore: -5,
          streakCount: 1,
          longestStreak: 3,
        ),
        onContinue: () {},
      ),
    );

    expect(find.text('-5'), findsOneWidget);
    expect(find.text('points higher'), findsOneWidget);
    expect(find.text('Notable decline'), findsOneWidget);
    expect(find.text('Need to talk to someone?'), findsOneWidget);
  });

  testWidgets('completion screen shows the visit numbers', (tester) async {
    var done = false;
    await _pump(
      tester,
      VisitCompleteView(
        result: _result,
        minutes: 32,
        streakGrew: true,
        onDone: () => done = true,
      ),
    );

    expect(find.text('Visit complete!'), findsOneWidget);
    expect(find.text('Your stress went down 4 points.'), findsOneWidget);
    expect(find.text('32 min'), findsOneWidget);
    expect(find.text('+4'), findsOneWidget);
    expect(find.text('8 days'), findsOneWidget);
    expect(find.text('Day 5'), findsOneWidget);
    await tester.tap(find.text('Done'));
    expect(done, isTrue);
  });

  group('StressLevel (one score, without "of 16")', () {
    test('0-5 low, 6-10 moderate, 11-16 high', () {
      expect(StressLevel.of(0), StressLevel.low);
      expect(StressLevel.of(5), StressLevel.low);
      expect(StressLevel.of(6), StressLevel.moderate);
      expect(StressLevel.of(10), StressLevel.moderate);
      expect(StressLevel.of(11), StressLevel.high);
      expect(StressLevel.of(16), StressLevel.high);
    });

    test('labels say the level in words', () {
      expect(StressLevel.of(8).label, 'Moderate stress');
      expect(StressLevel.low.range, '0–5 Low');
    });
  });
}
