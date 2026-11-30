import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/legal.dart';
import '../../../core/logger.dart';

/// The user's privacy choices, saved on the profile (supabase/consents.sql).
class ConsentState {
  const ConsentState({
    required this.community,
    required this.ai,
    required this.version,
    required this.aiNoticeSeen,
  });

  /// Optional Consent A: posts, comments, likes and My Day are shared.
  final bool community;

  /// Optional Consent B: the AI Wellness Assistant (ai_consent_at set).
  final bool ai;

  /// The policy version the user last agreed to.
  final String? version;

  /// The one-time AI notice was shown.
  final bool aiNoticeSeen;

  /// The policy changed since the user agreed: show it once more.
  bool get needsReview => version != kConsentVersion;
}

/// The two optional choices made on the Privacy and Consent page.
class ConsentChoices {
  const ConsentChoices({required this.community, required this.ai});

  final bool community;
  final bool ai;
}

class ConsentRepository {
  ConsentRepository(this._client);

  final SupabaseClient _client;

  String? get _uid => _client.auth.currentUser?.id;

  /// Null when signed out, or when supabase/consents.sql has not been run
  /// yet (then nothing is blocked on the phone; the server decides).
  Future<ConsentState?> load() async {
    final uid = _uid;
    if (uid == null) return null;
    try {
      final row = await _client
          .from('profiles')
          .select(
            'consent_a, ai_consent_at, consent_version, consent_b_notice_seen',
          )
          .eq('id', uid)
          .maybeSingle();
      if (row == null) return null;
      return ConsentState(
        community: (row['consent_a'] as bool?) ?? false,
        ai: row['ai_consent_at'] != null,
        version: row['consent_version'] as String?,
        aiNoticeSeen: (row['consent_b_notice_seen'] as bool?) ?? false,
      );
    } on PostgrestException catch (e) {
      logDebug('Consent columns missing? Run supabase/consents.sql: $e');
      return null;
    }
  }

  /// "I Agree" on the Privacy and Consent page (Google sign-up, or an
  /// existing user after a policy update). Keeps the date AI was first
  /// allowed when it stays on.
  Future<void> agree(ConsentChoices choices) async {
    final uid = _uid;
    if (uid == null) return;
    final current = await load();
    final now = DateTime.now().toUtc().toIso8601String();
    await _client
        .from('profiles')
        .update({
          'consent_a': choices.community,
          if (!choices.ai)
            'ai_consent_at': null
          else if (current == null || !current.ai)
            'ai_consent_at': now,
          'consented_at': now,
          'consent_version': kConsentVersion,
        })
        .eq('id', uid);
  }

  /// The Consent A switch (Settings, or "Turn on Community sharing").
  Future<void> setCommunity(bool allowed) async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('profiles')
        .update({'consent_a': allowed})
        .eq('id', uid);
  }

  Future<void> markAiNoticeSeen() async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('profiles')
        .update({'consent_b_notice_seen': true})
        .eq('id', uid);
  }
}

final consentRepositoryProvider = Provider<ConsentRepository>(
  (ref) => ConsentRepository(Supabase.instance.client),
);

/// The signed-in user's choices. Invalidate after changing them.
final consentStateProvider = FutureProvider.autoDispose<ConsentState?>(
  (ref) => ref.watch(consentRepositoryProvider).load(),
);
