import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Optional Consent B: whether the user allows EcoWell to send chat and
/// visit data to the AI service. Stored as `profiles.ai_consent_at`; the
/// `ai` Edge Function refuses every request (403) while it is empty, so
/// withdrawing it stops AI calls at once.
class AiConsentRepository {
  AiConsentRepository(this._client);

  final SupabaseClient _client;

  String? get _uid => _client.auth.currentUser?.id;

  Future<bool> isGiven() async {
    final uid = _uid;
    if (uid == null) return false;
    final row = await _client
        .from('profiles')
        .select('ai_consent_at')
        .eq('id', uid)
        .maybeSingle();
    return row?['ai_consent_at'] != null;
  }

  Future<void> set({required bool allowed}) async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('profiles')
        .update({
          'ai_consent_at': allowed
              ? DateTime.now().toUtc().toIso8601String()
              : null,
        })
        .eq('id', uid);
  }
}

final aiConsentRepositoryProvider = Provider<AiConsentRepository>(
  (ref) => AiConsentRepository(Supabase.instance.client),
);

/// True when the signed-in user allowed AI features.
final aiConsentProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(aiConsentRepositoryProvider).isGiven(),
);
