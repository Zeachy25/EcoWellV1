import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/auth_error.dart';
import '../../../../shared/widgets/code_field.dart';
import '../../../../shared/widgets/resend_code_button.dart';

/// The "type the 6-digit code from the email" page, shared by sign-up
/// (VerifyEmailScreen) and forgot-password (ResetCodeScreen).
class EmailCodeView extends StatefulWidget {
  const EmailCodeView({
    super.key,
    required this.title,
    required this.icon,
    required this.message,
    required this.buttonLabel,
    required this.backRoute,
    required this.verify,
    required this.resend,
  });

  final String title;
  final IconData icon;
  final String message;
  final String buttonLabel;

  /// Where the app-bar back button goes.
  final String backRoute;

  /// Checks the typed code. Throws (an auth error) when it is wrong.
  final Future<void> Function(String code) verify;

  /// Sends a new code by email.
  final Future<void> Function() resend;

  @override
  State<EmailCodeView> createState() => _EmailCodeViewState();
}

class _EmailCodeViewState extends State<EmailCodeView> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await widget.verify(_code.text.trim());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyAuthError(e))));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: BackButton(onPressed: () => context.go(widget.backRoute)),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Icon(widget.icon, size: 64, color: scheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Enter your code',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(widget.message, textAlign: TextAlign.center),
                  const SizedBox(height: 24),
                  CodeField(controller: _code),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _loading ? null : _verify,
                    child: _loading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(widget.buttonLabel),
                  ),
                  ResendCodeButton(onResend: widget.resend),
                  TextButton(
                    onPressed: () => context.go('/login'),
                    child: const Text('Back to log in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
