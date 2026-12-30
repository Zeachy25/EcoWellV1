import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/auth_error.dart';
import '../data/auth_repository.dart';

// The password rules, used by both the live line and the final check.
bool _longEnough(String v) => v.length >= 8;
bool _hasLetter(String v) => RegExp(r'[A-Za-z]').hasMatch(v);
bool _hasNumber(String v) => RegExp(r'\d').hasMatch(v);

/// Settings > Change password, for a signed-in user. Asks for the current
/// password first, so someone holding an unlocked phone cannot take over the
/// account. Google-only accounts have no password yet, so they set one.
///
/// Pops with true when the password was changed.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final bool _hasPassword;
  bool _hideCurrent = true;
  bool _hideNew = true;
  bool _saving = false;

  /// Shown under the current password field when the server rejects it.
  String? _currentError;

  /// Any other problem (no internet, too many attempts...).
  String? _error;

  @override
  void initState() {
    super.initState();
    _hasPassword = ref.read(authRepositoryProvider).hasPassword;
  }

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _currentError = null;
    });
    final auth = ref.read(authRepositoryProvider);
    try {
      if (_hasPassword && !await auth.isCurrentPassword(_current.text)) {
        if (mounted) {
          setState(() => _currentError = 'Your current password is incorrect');
        }
        return;
      }
      await auth.updatePassword(_password.text);
      // Lets the phone's password manager offer to save the new password.
      TextInput.finishAutofillContext();
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The reset-by-code pages only open when signed out, so log out first.
  Future<void> _forgot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Forgot your password?'),
        content: const Text(
          'You will be logged out. Then enter your email and we will send '
          'you a code to set a new password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out and reset'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // Kept because signing out removes this screen.
    final router = GoRouter.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
      router.go('/forgot-password');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validateNew(String? v) {
    if (v == null || !_longEnough(v)) return 'Use at least 8 characters';
    if (!_hasLetter(v) || !_hasNumber(v)) {
      return 'Include at least one letter and one number';
    }
    if (_hasPassword && v == _current.text) {
      return 'Choose a password different from your current one';
    }
    return null;
  }

  Widget _eye(bool hidden, VoidCallback onPressed) => IconButton(
    tooltip: hidden ? 'Show password' : 'Hide password',
    icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
    onPressed: onPressed,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = _hasPassword ? 'Change password' : 'Set a password';
    return PopScope(
      // Do not leave halfway through saving.
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AutofillGroup(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _hasPassword
                          ? 'Enter your current password, then choose a new '
                                'one.'
                          : 'You sign in with Google. Set a password to also '
                                'log in with your email.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_hasPassword) ...[
                      TextFormField(
                        controller: _current,
                        enabled: !_saving,
                        obscureText: _hideCurrent,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'Current password',
                          errorText: _currentError,
                          suffixIcon: _eye(
                            _hideCurrent,
                            () => setState(() => _hideCurrent = !_hideCurrent),
                          ),
                        ),
                        onChanged: (_) {
                          if (_currentError != null) {
                            setState(() => _currentError = null);
                          }
                        },
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'Enter your current password'
                            : null,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: _saving ? null : _forgot,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextFormField(
                      controller: _password,
                      enabled: !_saving,
                      obscureText: _hideNew,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'New password',
                        errorMaxLines: 2,
                        suffixIcon: _eye(
                          _hideNew,
                          () => setState(() => _hideNew = !_hideNew),
                        ),
                      ),
                      validator: _validateNew,
                    ),
                    // Rebuilds only this line on every key press.
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _password,
                      builder: (_, value, _) => _PasswordRules(value.text),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirm,
                      enabled: !_saving,
                      obscureText: _hideNew,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _save(),
                      decoration: const InputDecoration(
                        labelText: 'Confirm new password',
                      ),
                      validator: (v) =>
                          v != _password.text ? 'Passwords do not match' : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(title),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The password rules on one line, each ticked off while typing. Hidden
/// while the field is empty and again once every rule is met.
class _PasswordRules extends StatelessWidget {
  const _PasswordRules(this.password);

  final String password;

  @override
  Widget build(BuildContext context) {
    final rules = [
      ('8+ characters', _longEnough(password)),
      ('Letter', _hasLetter(password)),
      ('Number', _hasNumber(password)),
    ];
    final show = password.isNotEmpty && rules.any((rule) => !rule.$2);
    return AnimatedSize(
      duration: const Duration(milliseconds: 150),
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              // Shrinks instead of wrapping on small screens or large text.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  children: [
                    for (final (label, met) in rules)
                      _rule(context, label, met),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _rule(BuildContext context, String label, bool met) {
    final theme = Theme.of(context);
    final color = met
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            met ? Icons.check_circle : Icons.circle_outlined,
            size: 14,
            color: color,
            semanticLabel: met ? 'Done' : 'Not yet',
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}