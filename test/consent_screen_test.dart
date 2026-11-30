import 'package:ecowell/core/constants/legal.dart';
import 'package:ecowell/features/auth/data/consent_repository.dart';
import 'package:ecowell/features/auth/presentation/consent_screen.dart';
import 'package:ecowell/shared/widgets/consent_checkbox_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('I Agree works only after the required box', (tester) async {
    ConsentChoices? result;
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await ConsentScreen.open(context);
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Privacy and Consent'), findsOneWidget);
    final agree = find.widgetWithText(FilledButton, 'I Agree');
    expect(tester.widget<FilledButton>(agree).onPressed, isNull);

    // Optional A on, B left off: still cannot agree.
    await _scrollTo(tester, find.textContaining(kConsentATitle));
    await tester.tap(find.textContaining(kConsentATitle));
    await tester.pump();
    expect(tester.widget<FilledButton>(agree).onPressed, isNull);

    // The required box enables it.
    await _scrollTo(tester, find.textContaining('I have read and understood'));
    await tester.tap(find.textContaining('I have read and understood'));
    await tester.pump();
    expect(tester.widget<FilledButton>(agree).onPressed, isNotNull);

    await tester.tap(agree);
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result?.community, isTrue);
    expect(result?.ai, isFalse);
  });

  testWidgets('closing without agreeing returns nothing', (tester) async {
    ConsentChoices? result;
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await ConsentScreen.open(context);
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('sign-up box ticks only after agreeing', (tester) async {
    final formKey = GlobalKey<FormState>();
    ConsentChoices? seen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: formKey,
            child: ConsentCheckboxField(onChanged: (v) => seen = v),
          ),
        ),
      ),
    );
    expect(
      find.textContaining('I have read and agree to the'),
      findsOneWidget,
    );
    expect(formKey.currentState!.validate(), isFalse);

    // Ticking opens the policy instead of ticking.
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Privacy and Consent'), findsOneWidget);

    await _scrollTo(tester, find.textContaining('I have read and understood'));
    await tester.tap(find.textContaining('I have read and understood'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'I Agree'));
    await tester.pumpAndSettle();

    expect(seen, isNotNull);
    expect(seen!.community, isFalse); // A and B start unticked
    expect(seen!.ai, isFalse);
    expect(formKey.currentState!.validate(), isTrue);
    expect(find.textContaining('Community Feed: Off'), findsOneWidget);
  });

  test('a saved older policy version needs review', () {
    const old = ConsentState(
      community: true,
      ai: false,
      version: '2026-10',
      aiNoticeSeen: false,
    );
    const current = ConsentState(
      community: true,
      ai: false,
      version: kConsentVersion,
      aiNoticeSeen: false,
    );
    expect(old.needsReview, isTrue);
    expect(current.needsReview, isFalse);
  });
}
