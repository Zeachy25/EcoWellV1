import 'package:ecowell/features/auth/presentation/widgets/email_code_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _host({
  required Future<void> Function(String code) verify,
  Future<void> Function()? resend,
}) => MaterialApp(
  home: EmailCodeView(
    title: 'Confirm your email',
    icon: Icons.mark_email_unread_outlined,
    message: 'We sent a code.',
    buttonLabel: 'Confirm',
    backRoute: '/register',
    verify: verify,
    resend: resend ?? () async {},
  ),
);

void main() {
  testWidgets('a short code is refused before anything is sent', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_host(verify: (_) async => calls++));
    await tester.enterText(find.byType(TextFormField), '123');
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    expect(find.text('Enter the 6-digit code'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('the typed code is verified', (tester) async {
    String? sent;
    await tester.pumpWidget(_host(verify: (code) async => sent = code));
    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sent, '123456');
  });

  testWidgets('a wrong code shows the error and the button works again', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        verify: (_) async =>
            throw const AuthException('Token has expired or is invalid'),
      ),
    );
    await tester.enterText(find.byType(TextFormField), '000000');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget); // not stuck loading
  });
}
