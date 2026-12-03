import 'package:ecowell/core/constants/pss4.dart';
import 'package:ecowell/features/dashboard/data/dashboard_repository.dart';
import 'package:ecowell/features/dashboard/domain/dashboard_models.dart';
import 'package:ecowell/features/visit/domain/visit_models.dart';
import 'package:ecowell/features/visit/presentation/pss_questionnaire.dart';
import 'package:ecowell/features/visit/presentation/visit_baseline_view.dart';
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
        eyebrow: 'Before your visit',
        title: 'Welcome to Mini Forest',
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

  testWidgets('starting point shows the PSS-4 total of the answers', (
    tester,
  ) async {
    var started = false;
    await _pump(
      tester,
      VisitBaselineView(
        placeName: 'Mini Forest',
        preAnswers: const [2, 1, 1, 2], // 2 + 3 + 3 + 2 = 10
        onStart: () => started = true,
      ),
    );

    expect(find.textContaining('10 of 16'), findsOneWidget);
    await tester.tap(find.text('Start visit'));
    expect(started, isTrue);
  });

  testWidgets('result shows the score, its band and before / after', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var continued = false;
    await _pump(
      tester,
      VisitResultView(result: _result, onContinue: () => continued = true),
    );

    expect(find.text('+4'), findsOneWidget);
    expect(find.text('points calmer'), findsOneWidget);
    expect(find.text('Moderate improvement'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('before 9, after 5')),
      findsOneWidget,
    );
    expect(find.textContaining('dropped by 4 points'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    expect(continued, isTrue);
    // Disposed here: a tear-down runs after the check for open handles.
    semantics.dispose();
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
}
