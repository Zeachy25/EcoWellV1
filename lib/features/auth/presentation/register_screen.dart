import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/auth_error.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/consent_checkbox_field.dart';
import '../data/auth_repository.dart';
import '../data/consent_repository.dart';
import '../domain/person_name.dart';
import 'widgets/auth_form_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _middle = TextEditingController();
  String _suffix = '';
  final _email = TextEditingController();
  final _birthdateText = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  DateTime? _birthdate;
  bool _loading = false;
  bool _obscure = true;

  /// Optional Consent B: unticked unless the user chooses it.
  /// Set by "I Agree" on the Privacy and Consent page; null = not agreed.
  ConsentChoices? _consent;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _middle.dispose();
    _email.dispose();
    _birthdateText.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  PersonName get _personName => PersonName(
    first: _first.text,
    middleInitial: _middle.text,
    last: _last.text,
    suffix: _suffix,
  );

  @override
  void initState() {
    super.initState();
    // The "Your name on EcoWell" preview follows the typing.
    for (final c in [_first, _last, _middle]) {
      c.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _pickBirthdate() async {
    final picked = await showBirthdatePicker(context, _birthdate);
    if (picked == null || !mounted) return;
    setState(() {
      _birthdate = picked;
      _birthdateText.text = formatBirthdate(picked);
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final res = await ref
          .read(authRepositoryProvider)
          .signUp(
            email: _email.text.trim(),
            password: _password.text,
            name: _personName,
            birthdate: _birthdate!,
            consentA: _consent?.community ?? false,
            aiConsent: _consent?.ai ?? false,
          );
      if (res.session == null && mounted) {
        // Email confirmation is ON in Supabase: ask for the 6-digit code.
        context.go('/verify-email', extra: _email.text.trim());
      }
      // If a session exists, the router redirects to /home automatically.
    } catch (e) {
      _showMessage(friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // --- design only: login look ---
  @override
  Widget build(BuildContext context) {
    final fieldTextStyle = TextStyle(
      color: context.eco.textPrimary,
      fontSize: Responsive.fontSize(context, 15),
    );
    final gap = SizedBox(height: Responsive.size(context, 18));

    return Scaffold(
      backgroundColor: context.eco.surface,
      appBar: AppBar(
        backgroundColor: context.eco.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Color(0xFF2E8B57)),
        title: Text(
          'Create account',
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 22),
            fontWeight: FontWeight.w800,
            color: const Color(0xFF2E8B57),
            letterSpacing: -0.5,
          ),
        ),
        leading: BackButton(onPressed: () => context.go('/login')),
      ),
      body: OrganicBackgroundCircles(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: Responsive.horizontalPadding(context),
              vertical: Responsive.size(context, 24),
            ),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  // First and last name side by side.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _first,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.givenName],
                          style: fieldTextStyle,
                          decoration: authInputDecoration(
                            context,
                            'First name',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter your first name'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _last,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.familyName],
                          style: fieldTextStyle,
                          decoration: authInputDecoration(context, 'Last name'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter your last name'
                              : null,
                        ),
                      ),
                    ],
                  ),
                  gap,
                  // Middle initial (optional) and suffix side by side.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _middle,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 2,
                          style: fieldTextStyle,
                          decoration: authInputDecoration(
                            context,
                            'Middle initial (optional)',
                          ).copyWith(counterText: ''),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _suffix,
                          style: fieldTextStyle,
                          decoration: authInputDecoration(context, 'Suffix'),
                          items: [
                            for (final s in PersonName.suffixes)
                              DropdownMenuItem(
                                value: s,
                                child: Text(s.isEmpty ? 'None' : s),
                              ),
                          ],
                          onChanged: (v) => setState(() => _suffix = v ?? ''),
                        ),
                      ),
                    ],
                  ),
                  if (_personName.full.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: context.eco.accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(
                              text: 'Your name on EcoWell: ',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            TextSpan(text: _personName.full),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 13),
                          color: context.eco.accent,
                        ),
                      ),
                    ),
                  ],
                  gap,
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    style: fieldTextStyle,
                    decoration: authInputDecoration(context, 'Email'),
                    validator: (v) => (v == null || !v.contains('@'))
                        ? 'Enter a valid email'
                        : null,
                  ),
                  gap,
                  TextFormField(
                    controller: _birthdateText,
                    readOnly: true,
                    onTap: _pickBirthdate,
                    style: fieldTextStyle,
                    decoration: authInputDecoration(
                      context,
                      'Birthdate',
                      suffixIcon: Icon(
                        Icons.calendar_today,
                        color: context.eco.textSecondary,
                      ),
                      helperText: 'EcoWell is for users aged 18 to 60',
                    ),
                    validator: (_) {
                      if (_birthdate == null) return 'Select your birthdate';
                      if (!AuthRepository.isEligibleAge(_birthdate!)) {
                        return 'EcoWell is only for users aged 18 to 60';
                      }
                      return null;
                    },
                  ),
                  gap,
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    style: fieldTextStyle,
                    decoration: authInputDecoration(
                      context,
                      'Password',
                      helperText:
                          'At least 8 characters, with letters and numbers',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off,
                          color: context.eco.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.length < 8) {
                        return 'Use at least 8 characters';
                      }
                      if (!RegExp(r'[A-Za-z]').hasMatch(v) ||
                          !RegExp(r'\d').hasMatch(v)) {
                        return 'Include at least one letter and one number';
                      }
                      return null;
                    },
                  ),
                  gap,
                  TextFormField(
                    controller: _confirm,
                    obscureText: _obscure,
                    style: fieldTextStyle,
                    decoration: authInputDecoration(
                      context,
                      'Confirm password',
                    ),
                    validator: (v) =>
                        v != _password.text ? 'Passwords do not match' : null,
                  ),
                  gap,
                  ConsentCheckboxField(
                    onChanged: (v) => setState(() => _consent = v),
                  ),
                  SizedBox(height: Responsive.size(context, 20)),

                  // Sign up button (login gradient button)
                  // Stays faded until the Terms and Privacy Policy are agreed.
                  AuthGradientButton(
                    label: 'Sign up',
                    loading: _loading,
                    onPressed: _consent == null ? null : _submit,
                  ),
                  SizedBox(height: Responsive.size(context, 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
