import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:ecowell/features/visit/presentation/arrival_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<bool?> open(WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showArrivalDialog(
                  context,
                  const GreenSpace(
                    id: 'p1',
                    name: 'Mati Forest Park',
                    lat: 6.95,
                    lng: 126.21,
                    boundary: [],
                  ),
                );
              },
              child: const Text('arrive'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('arrive'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('shows the place and the two choices', (tester) async {
    await open(tester);
    expect(find.text("YOU'RE HERE"), findsOneWidget);
    expect(find.text('You made it to Mati Forest Park!'), findsOneWidget);
    expect(find.text('Check in'), findsOneWidget);
    expect(find.text('Maybe later'), findsOneWidget);
  });

  testWidgets('Check in returns true, Maybe later false', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showArrivalDialog(
                context,
                const GreenSpace(
                  id: 'p1',
                  name: 'Mati Forest Park',
                  lat: 6.95,
                  lng: 126.21,
                  boundary: [],
                ),
              );
            },
            child: const Text('arrive'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('arrive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check in'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    await tester.tap(find.text('arrive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
