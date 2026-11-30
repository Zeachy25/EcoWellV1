import 'package:ecowell/core/theme.dart';
import 'package:ecowell/features/ai/data/ai_consent_repository.dart';
import 'package:ecowell/features/ai/data/ai_providers.dart';
import 'package:ecowell/features/ai/presentation/ai_chat_screen.dart';
import 'package:ecowell/features/auth/data/consent_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChat extends AiChatController {
  @override
  AiChatState build() => const AiChatState(loading: false);
}

class _FakeConsentRepo implements ConsentRepository {
  @override
  Future<ConsentState?> load() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  // The consent card's FilledButton sat in a Row while the theme gives it an
  // infinite minimum width: layout failed, the composer never laid out, and
  // going back crashed with `_owner != null`.
  testWidgets('AI chat with Consent B off lays out and closes cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiChatControllerProvider.overrideWith(_FakeChat.new),
          aiConsentProvider.overrideWith((ref) async => false),
          consentRepositoryProvider.overrideWithValue(_FakeConsentRepo()),
        ],
        child: MaterialApp(
          theme: buildLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AiChatScreen()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('The AI Assistant is off'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
