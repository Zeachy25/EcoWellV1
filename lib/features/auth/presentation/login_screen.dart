import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/auth_error.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../data/auth_repository.dart';
import 'sign_in_transition_screen.dart';
import 'widgets/auth_form_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;

  /// Continue with Google was tapped and the browser is opening: only the
  /// button shows a spinner.
  bool _googleStarted = false;

  /// The browser covered the app: "Signing in…" replaces the form, so it is
  /// what the user sees on coming back, until the session arrives and the
  /// router moves on to the welcome screen.
  bool _googlePending = false;
  Timer? _googleTimeout;

  /// After coming back from Google, how long to wait for the session.
  static const _googleWait = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _googleTimeout?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .signIn(email: _email.text.trim(), password: _password.text);
      // The router redirects to /home automatically once signed in.
    } catch (e) {
      _showMessage(friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _loading = true;
      _googleStarted = true;
    });
    try {
      final opened = await ref.read(authRepositoryProvider).signInWithGoogle();
      // The browser opens. After the user finishes, the app returns through
      // the deep link and the router moves on to the welcome screen.
      if (!opened) _stopGoogle('Could not open Google sign-in.');
    } catch (e) {
      _stopGoogle(friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The browser opened: switch to "Signing in…" while hidden. Back from
  /// the browser: give the session a moment to arrive. While the browser is
  /// open (app in the background) nothing times out.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_googleStarted && !_googlePending) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _googleTimeout?.cancel();
      if (!_googlePending) setState(() => _googlePending = true);
      return;
    }
    if (state != AppLifecycleState.resumed || !_googlePending) return;
    _googleTimeout?.cancel();
    _googleTimeout = Timer(_googleWait, () {
      if (supabase.auth.currentSession == null) {
        _stopGoogle('Google sign-in was cancelled. Please try again.');
      }
    });
  }

  void _stopGoogle(String message) {
    _googleTimeout?.cancel();
    if (!mounted) return;
    setState(() {
      _googleStarted = false;
      _googlePending = false;
    });
    _showMessage(message);
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (_googlePending) {
      return const Scaffold(
        body: SignInTransitionView(
          title: 'Signing in…',
          subtitle: 'Getting your EcoWell ready',
        ),
      );
    }

    final fieldTextStyle = TextStyle(
      color: context.eco.textPrimary,
      fontSize: Responsive.fontSize(context, 15),
    );

    return Scaffold(
      backgroundColor: context.eco.surface,
      body: OrganicBackgroundCircles(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: Responsive.horizontalPadding(context),
                vertical: Responsive.size(context, 24),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(height: Responsive.size(context, 12)),

                    // Title
                    Text(
                      'Login here',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 30),
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF2E8B57),
                        letterSpacing: -0.5,
                      ),
                    ),
                    SizedBox(height: Responsive.size(context, 16)),

                    // Subtitle
                    SizedBox(
                      width: MediaQuery.sizeOf(context).width * 0.65,
                      child: Text(
                        'Welcome back you\'ve\nbeen missed!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: Responsive.fontSize(context, 20),
                          fontWeight: FontWeight.w800,
                          color: context.eco.textPrimary,
                          height: 1.3,
                        ),
                      ),
                    ),
                    SizedBox(height: Responsive.size(context, 46)),

                    // Email field (floating label)
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      style: fieldTextStyle,
                      decoration: authInputDecoration(context, 'Email'),
                      validator: (v) => (v == null || !v.contains('@'))
                          ? 'Enter a valid email'
                          : null,
                    ),
                    SizedBox(height: Responsive.size(context, 18)),

                    // Password field (floating label)
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      style: fieldTextStyle,
                      decoration: authInputDecoration(
                        context,
                        'Password',
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility : Icons.visibility_off,
                            color: context.eco.textSecondary,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty)
                          ? 'Enter your password'
                          : null,
                    ),

                    // Forgot password link
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: Responsive.size(context, 8),
                          bottom: Responsive.size(context, 20),
                        ),
                        child: GestureDetector(
                          onTap: () => context.go('/forgot-password'),
                          child: Text(
                            'Forgot password?',
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 12),
                              fontWeight: FontWeight.w700,
                              color: context.eco.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Log in button
                    AuthGradientButton(
                      label: 'Log in',
                      loading: _loading,
                      onPressed: _submit,
                    ),

                    SizedBox(height: Responsive.size(context, 38)),

                    // "or" divider
                    Row(
                      children: [
                        Expanded(
                          child: Divider(
                            color: const Color(
                              0xFFD6E8DF,
                            ).withValues(alpha: 0.9),
                            thickness: 1,
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: Responsive.size(context, 14),
                          ),
                          child: Text(
                            'or',
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 13),
                              fontWeight: FontWeight.w500,
                              color: context.eco.textTertiary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Divider(
                            color: const Color(
                              0xFFD6E8DF,
                            ).withValues(alpha: 0.9),
                            thickness: 1,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: Responsive.size(context, 18)),

                    // Google button (old look, same onPressed as before)
                    Container(
                      width: double.infinity,
                      height: Responsive.size(context, 54),
                      decoration: BoxDecoration(
                        color: context.eco.surface,
                        borderRadius: BorderRadius.circular(
                          Responsive.radius(context, 14),
                        ),
                        border: Border.all(color: context.eco.cardBorder),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _loading ? null : _signInWithGoogle,
                          borderRadius: BorderRadius.circular(
                            Responsive.radius(context, 14),
                          ),
                          child: Center(
                            child: _loading
                                ? SizedBox(
                                    width: Responsive.size(context, 24),
                                    height: Responsive.size(context, 24),
                                    child: const CircularProgressIndicator(
                                      color: Color(0xFF2E8B57),
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Image.network(
                                        'https://upload.wikimedia.org/wikipedia/commons/thumb/c/c1/Google_%22G%22_logo.svg/120px-Google_%22G%22_logo.svg.png',
                                        width: Responsive.size(context, 22),
                                        height: Responsive.size(context, 22),
                                        errorBuilder:
                                            (
                                              context,
                                              error,
                                              stackTrace,
                                            ) => Text(
                                              'G',
                                              style: TextStyle(
                                                fontSize: Responsive.fontSize(
                                                  context,
                                                  22,
                                                ),
                                                fontWeight: FontWeight.w900,
                                                color: const Color(0xFFEA4335),
                                              ),
                                            ),
                                      ),
                                      SizedBox(
                                        width: Responsive.size(context, 10),
                                      ),
                                      Text(
                                        'Continue with Google',
                                        style: TextStyle(
                                          fontSize: Responsive.fontSize(
                                            context,
                                            15,
                                          ),
                                          fontWeight: FontWeight.w700,
                                          color: context.eco.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),

                    SizedBox(height: Responsive.size(context, 28)),

                    // Bottom row: switch to register
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          "Don't have an account? ",
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 14),
                            fontWeight: FontWeight.w600,
                            color: context.eco.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => context.go('/register'),
                          child: Text(
                            'Sign up',
                            style: TextStyle(
                              fontSize: Responsive.fontSize(context, 14),
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF2E8B57),
                            ),
                          ),
                        ),
                      ],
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
