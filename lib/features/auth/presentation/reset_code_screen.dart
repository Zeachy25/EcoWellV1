import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth_flags.dart';
import '../../../core/constants/auth_constants.dart';
import '../data/auth_repository.dart';
import 'widgets/email_code_view.dart';

/// Step 2 of "forgot password": the user types the 6-digit code from the
/// email. If it is right, the app moves on to "Set a new password".
class ResetCodeScreen extends ConsumerWidget {
  const ResetCodeScreen({super.key, required this.email});

  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.read(authRepositoryProvider);
    return EmailCodeView(
      title: 'Reset your password',
      icon: Icons.pin_outlined,
      message:
          'If an account exists for $email, we sent a '
          '$kEmailCodeLength-digit code to it. Check your spam folder too.',
      buttonLabel: 'Continue',
      backRoute: '/forgot-password',
      verify: (code) async {
        // Set the flag BEFORE verifying, so the router sends the user to the
        // "Set a new password" screen (not Home) when the session starts.
        final recovery = ref.read(passwordRecoveryProvider.notifier)..start();
        try {
          await auth.verifyRecoveryCode(email: email, code: code);
        } catch (_) {
          recovery.end();
          rethrow; // EmailCodeView shows the error
        }
        if (context.mounted) context.go('/reset-password');
      },
      resend: () async {
        await auth.sendPasswordReset(email);
      },
    );
  }
}
