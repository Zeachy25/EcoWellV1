import 'package:ecowell/features/runs/domain/run_models.dart';
import 'package:ecowell/features/runs/presentation/run_celebration_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RunRecord _run({int duration = 1458}) {
  final start = DateTime(2026, 11, 30, 15, 10);
  return RunRecord(
    id: 'r1',
    userId: 'u1',
    type: RunActivityType.run,
    startedAt: start,
    endedAt: start.add(Duration(seconds: duration)),
    distanceMeters: 3120,
    durationSeconds: duration,
    // No GPS path: the screen shows a leaf instead of the map, which also
    // keeps the map plugin out of this test.
    path: const [],
    title: 'Afternoon Run',
  );
}

Widget _app(
  RunRecord r,
  VoidCallback onDone, {
  VoidCallback? onShare,
  bool reduceMotion = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      disableAnimations: reduceMotion,
    ),
    child: Scaffold(
      body: RunCelebrationView(
        record: r,
        onDone: onDone,
        onShare: onShare ?? () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('shows the headline and the run numbers', (tester) async {
    await tester.pumpWidget(_app(_run(), () {}));
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('You moved, you breathed.\nWell done.'), findsOneWidget);
    expect(find.text('AFTERNOON RUN · SAVED'), findsOneWidget);
    expect(find.text('3.12 km'), findsNWidgets(2)); // map tag + row
    expect(find.text('24:18'), findsOneWidget);
    expect(find.text('Average pace'), findsOneWidget);
    expect(find.text('How you felt'), findsNothing);
  });

  testWidgets('Share and Done call back', (tester) async {
    var done = 0;
    var shared = 0;
    await tester.pumpWidget(
      _app(_run(), () => done++, onShare: () => shared++, reduceMotion: true),
    );
    await tester.pump();
    // The map area no longer closes the screen.
    await tester.tapAt(const Offset(195, 120));
    expect(done, 0);
    await tester.ensureVisible(find.text('Share this run'));
    await tester.tap(find.text('Share this run'));
    expect(shared, 1);
    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    expect(done, 1);
  });

  testWidgets('with animations off everything is there at once', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_run(), () {}, reduceMotion: true));
    await tester.pump();
    expect(find.text('Share this run'), findsOneWidget);
    final fades = tester.widgetList<FadeTransition>(
      find.descendant(
        of: find.byType(RunCelebrationView),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fades.every((f) => f.opacity.value == 1), isTrue);
  });
}
