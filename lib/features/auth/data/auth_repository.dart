import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../../core/constants/legal.dart';
import '../../../core/network/timeout_client.dart';
import '../../../core/offline/json_cache.dart';
import '../../../core/offline/offline_database.dart';
import '../../home/data/greeting_welcome_storage.dart';
import '../../home/data/name_clip.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../visit/data/visit_times_store.dart';
import '../domain/person_name.dart';

class AuthRepository {
  AuthRepository(this._client, {JsonCache? cache, NameClip? nameClip})
    : _cache = cache,
      _nameClip = nameClip;
  final SupabaseClient _client;
  final JsonCache? _cache;
  final NameClip? _nameClip;

  static const minAge = 18;
  static const maxAge = 60;

  /// Must match the Redirect URL in Supabase and the Android intent-filter.
  /// Used for Google sign-in and for the password reset link.
  static const deepLinkRedirect = 'io.supabase.ecowell://login-callback/';

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required PersonName name,
    required DateTime birthdate,
    bool consentA = false,
    bool aiConsent = false,
  }) async {
    final res = await _client.auth.signUp(
      email: email,
      password: password,
      data: {
        // The joined name ("Juan S. Dela Cruz Jr.") plus its parts; the
        // sign-up trigger saves both (supabase/name_parts.sql).
        'full_name': name.full,
        'first_name': name.first.trim(),
        'middle_initial': PersonName.initial(name.middleInitial),
        'last_name': name.last.trim(),
        'suffix': name.suffix.trim(),
        'birthdate': _formatDate(birthdate),
        'consent_version': kConsentVersion,
        // Optional Consents A and B; the sign-up trigger saves them on the
        // profile (supabase/consents.sql).
        'consent_a': consentA,
        'ai_consent': aiConsent,
      },
    );
    await GreetingWelcomeStorage.markPending(res.user?.id ?? '');
    return res;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  /// Opens the browser for Google sign-in; the app is reopened by deep link.
  Future<bool> signInWithGoogle() {
    return _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: deepLinkRedirect,
    );
  }

  /// Sends the "reset your password" email.
  Future<void> sendPasswordReset(String email) {
    return _client.auth.resetPasswordForEmail(
      email,
      redirectTo: deepLinkRedirect,
    );
  }

  /// Whether the signed-in user registered with an email and password.
  /// False for accounts made with Google only.
  bool get hasPassword {
    final user = _client.auth.currentUser;
    if (user?.email == null) return false;
    final identities = user!.identities;
    if (identities != null && identities.isNotEmpty) {
      return identities.any((i) => i.provider == 'email');
    }
    final providers = user.appMetadata['providers'];
    return providers is List && providers.contains('email');
  }

  /// Checks [password] against the signed-in user's account. Uses a separate
  /// short-lived client, so the app's own session (and the router, which
  /// listens to sign-ins) is not touched. Throws on network errors.
  Future<bool> isCurrentPassword(String password) async {
    final checker = SupabaseClient(
      AppConfig.supabaseUrl,
      AppConfig.supabaseKey,
      httpClient: TimeoutClient(),
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    try {
      await checker.auth.signInWithPassword(
        email: _client.auth.currentUser!.email!,
        password: password,
      );
      try {
        // Ends only the session made by this check.
        await checker.auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        // The password was right; a leftover session is harmless.
      }
      return true;
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid login credentials')) {
        return false;
      }
      rethrow;
    } finally {
      await checker.dispose();
    }
  }

  /// Sets a new password (from Settings, or after a password reset).
  Future<UserResponse> updatePassword(String newPassword) {
    return _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  /// For Google users (and old accounts): saves consent, and the birthdate
  /// when it is still missing. The database rejects ages outside 18-60.
  Future<void> completeProfile({DateTime? birthdate}) async {
    final uid = _client.auth.currentUser!.id;
    await _client
        .from('profiles')
        .update({
          if (birthdate != null) 'birthdate': _formatDate(birthdate),
          'consented_at': DateTime.now().toUtc().toIso8601String(),
          'consent_version': kConsentVersion,
        })
        .eq('id', uid);
  }

  /// Confirms a new account with the 6-digit code from the email.
  Future<AuthResponse> verifySignupCode({
    required String email,
    required String code,
  }) async {
    final res = await _client.auth.verifyOTP(
      email: email,
      token: code,
      type: OtpType.signup,
    );
    await GreetingWelcomeStorage.markPending(
      res.user?.id ?? res.session?.user.id ?? '',
    );
    return res;
  }

  Future<void> resendSignupCode(String email) async {
    await _client.auth.resend(type: OtpType.signup, email: email);
  }

  /// Checks the 6-digit password reset code. On success the user gets a
  /// temporary session and the app moves on to "Set a new password".
  Future<AuthResponse> verifyRecoveryCode({
    required String email,
    required String code,
  }) {
    return _client.auth.verifyOTP(
      email: email,
      token: code,
      type: OtpType.recovery,
    );
  }

  /// Signs out and removes the personal snapshots kept for offline use
  /// (profile, dashboard, feed, weather) and the recording of the user's
  /// name. Queued visits are left alone so they can still be synced when
  /// this user is online again.
  Future<void> signOut() async {
    final uid = _client.auth.currentUser?.id;
    if (uid != null) await _nameClip?.deleteFor(uid);
    await ReminderScheduler.cancelAll();
    await _cache?.clearPersonal();
    // Arrival and departure times are kept per place, not per user.
    await VisitTimesStore().clearAll();
    await _client.auth.signOut();
  }

  /// Deletes the account and all its data (Data Privacy Act, right to
  /// erasure): the `delete-account` Edge Function removes the files and
  /// the user (every table row goes with it), then this phone forgets
  /// everything it kept. Throws when the server could not delete it.
  Future<void> deleteAccount() async {
    final uid = _client.auth.currentUser?.id;
    await _client.functions.invoke(
      'delete-account',
      body: const {'confirm': 'DELETE'},
    );
    if (uid != null) {
      await _nameClip?.deleteFor(uid);
      await OfflineDatabase.instance.clearUser(uid);
    }
    await ReminderScheduler.cancelAll();
    await _cache?.clearPersonal();
    await VisitTimesStore().clearAll();
    // The user no longer exists on the server: only end the local session.
    await _client.auth.signOut(scope: SignOutScope.local);
  }

  static String _formatDate(DateTime d) => d.toIso8601String().substring(0, 10);

  static int ageOf(DateTime birthdate) {
    final now = DateTime.now();
    var age = now.year - birthdate.year;
    final hadBirthday =
        now.month > birthdate.month ||
        (now.month == birthdate.month && now.day >= birthdate.day);
    if (!hadBirthday) age--;
    return age;
  }

  static bool isEligibleAge(DateTime birthdate) {
    final age = ageOf(birthdate);
    return age >= minAge && age <= maxAge;
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    Supabase.instance.client,
    cache: ref.watch(jsonCacheProvider),
    nameClip: ref.watch(nameClipProvider),
  ),
);