import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/auth_constants.dart';
import '../data/auth_repository.dart';
import 'widgets/email_code_view.dart';

/// Shown after sign-up: the user types the 6-digit code from the email.
class VerifyEmailScreen extends ConsumerWidget {
  const VerifyEmailScreen({super.key, required this.email});

  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.read(authRepositoryProvider);
    return EmailCodeView(
      title: 'Confirm your email',
      icon: Icons.mark_email_unread_outlined,
      message:
          'We sent a $kEmailCodeLength-digit code to $email. It can take '
          'a minute to arrive. Check your spam folder too.',
      buttonLabel: 'Confirm',
      backRoute: '/register',
      // Signed in afterwards: the router sends the user to Home.
      verify: (code) async {
        await auth.verifySignupCode(email: email, code: code);
      },
      resend: () async {
        await auth.resendSignupCode(email);
      },
    );
  }
}
