import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../domain/ai_message.dart';

class AiRepository {
  AiRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  String get _uid => _client.auth.currentUser?.id ?? '';

  String get _cacheKey => CacheKeys.aiChat(_uid);

  final _arrivals = StreamController<List<AiMessage>>.broadcast();

  /// Messages the assistant wrote first (a suggestion, a stress check
  /// message or a visit summary), as they arrive. The assistant bubble
  /// shows them as a preview with a count; an open chat adds them.
  Stream<List<AiMessage>> get arrivals => _arrivals.stream;

  void _arrived(List<AiMessage> messages) {
    if (messages.isEmpty || _arrivals.isClosed) return;
    _arrivals.add(messages);
  }

  void dispose() => _arrivals.close();

  /// Messages saved on this phone, available immediately and offline.
  Future<List<AiMessage>> loadCachedHistory() async {
    if (_uid.isEmpty) return const [];
    final raw = await _cache.read(_cacheKey);
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map) AiMessage.fromJson(Map<String, dynamic>.from(row)),
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  /// Loads the server history and keeps offline-only messages in place.
  Future<List<AiMessage>> fetchHistory() async {
    final cached = await loadCachedHistory();
    if (_uid.isEmpty) return cached;
    try {
      final rows = await _historyRows();

      final server = [
        for (final row in rows)
          AiMessage.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
      final serverIds = {for (final message in server) message.id};
      final localOnly = cached.where(
        (message) => message.isLocal && !serverIds.contains(message.id),
      );
      final merged = [...server, ...localOnly]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      await cacheMessages(merged);
      return merged;
    } catch (e) {
      logDebug('AI history fetch failed, using saved copy: $e');
      return cached;
    }
  }

  /// The last 100 messages. Falls back to the older columns when
  /// supabase/ai_nudges.sql (kind, meta) has not been run yet.
  Future<List<dynamic>> _historyRows() async {
    Future<List<dynamic>> load(String columns) async =>
        await _client
                .from('chat_messages')
                .select(columns)
                .eq('user_id', _uid)
                .order('created_at', ascending: true)
                .limit(100)
                .timeout(const Duration(seconds: 8))
            as List<dynamic>;
    try {
      return await load('id, role, content, action, kind, meta, created_at');
    } on PostgrestException catch (e) {
      if (e.code != '42703') rethrow; // 42703: column does not exist
      return load('id, role, content, action, created_at');
    }
  }

  /// The assistant writes first: [kind] 'suggestion' (something to do now)
  /// or 'stress_check' (about the check with [checkScore] just taken).
  /// Returns the saved messages; empty when AI features are off, it is
  /// too soon after the last one, or the service is unavailable.
  Future<List<AiMessage>> nudge({
    required AiMessageKind kind,
    List<String> nearby = const [],
    String? weather,
    int? checkScore,
    String? timing,
  }) async {
    if (_uid.isEmpty || kind == AiMessageKind.visit) return const [];
    try {
      final response = await _client.functions
          .invoke(
            'ai',
            body: {
              'mode': 'nudge',
              'kind': kind.wire,
              'nearby': nearby,
              'weather': ?weather,
              'check_score': ?checkScore,
              'timing': ?timing,
            },
          )
          .timeout(const Duration(seconds: 35));
      final messages = _messagesFrom(response.data);
      _arrived(messages);
      return messages;
    } catch (e) {
      logDebug('Assistant message (${kind.wire}) not sent: $e');
      rethrow;
    }
  }

  List<AiMessage> _messagesFrom(Object? data) {
    if (data is! Map) return const [];
    final rows = data['messages'];
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row is Map) AiMessage.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  Future<void> cacheMessages(List<AiMessage> messages) async {
    if (_uid.isEmpty) return;
    await _cache.write(_cacheKey, [for (final m in messages) m.toJson()]);
  }

  Future<AiReply> sendMessage(
    String text, {
    List<String> nearby = const [],
    String? weather,
  }) async {
    try {
      final response = await _client.functions
          .invoke(
            'ai',
            body: {
              'message': text,
              'nearby': nearby,
              'weather': ?weather,
            },
          )
          .timeout(const Duration(seconds: 35));

      final data = response.data;
      if (data is Map) {
        final reply = (data['reply'] as String?)?.trim();
        if (reply != null && reply.isNotEmpty) {
          final rawMessages = data['messages'];
          final messages = rawMessages is List
              ? [
                  for (final row in rawMessages)
                    if (row is Map)
                      AiMessage.fromJson(Map<String, dynamic>.from(row)),
                ]
              : const <AiMessage>[];
          return AiReply(
            reply: reply,
            crisis: data['crisis'] == true,
            action: AiMessage.actionFromJson(data['action']),
            messages: messages,
          );
        }
      }
      throw const AiException(
        'ai_unavailable',
        'The AI assistant is unavailable right now.',
      );
    } on FunctionException catch (e) {
      final code = _codeFrom(e);
      throw AiException(code, _messageFor(code, e));
    } on TimeoutException {
      throw const AiException(
        'timeout',
        'The AI assistant took too long to respond.',
      );
    } on AiException {
      rethrow;
    } catch (e) {
      logDebug('AI request failed: $e');
      throw const AiException(
        'offline',
        'You appear to be offline. Showing a local suggestion instead.',
      );
    }
  }

  /// The AI coach's short note about a finished visit (saved with the
  /// visit on the server). Null when AI features are off, the phone is
  /// offline or the service fails; the result screen then shows no note.
  Future<String?> summarizeVisit({
    required String visitId,
    required String placeName,
    required int preScore,
    required int postScore,
    required int minutes,
    int? quietRating,
    String? weather,
  }) async {
    try {
      final response = await _client.functions
          .invoke(
            'ai',
            body: {
              'mode': 'visit_summary',
              'visit': {
                'visit_id': visitId,
                'place_name': placeName,
                'pre_score': preScore,
                'post_score': postScore,
                'minutes': minutes,
                'quiet_rating': ?quietRating,
                'weather': ?weather,
              },
            },
          )
          .timeout(const Duration(seconds: 30));
      // The same note also arrives as a chat message from the assistant.
      _arrived(_messagesFrom(response.data));
      final summary = (response.data is Map)
          ? (response.data as Map)['summary']
          : null;
      return summary is String && summary.trim().isNotEmpty
          ? summary.trim()
          : null;
    } catch (e) {
      logDebug('Visit summary not available: $e');
      return null;
    }
  }

  String _codeFrom(FunctionException error) {
    final details = error.details;
    if (details is Map && details['code'] is String) {
      return details['code'] as String;
    }
    if (details is String) {
      try {
        final decoded = jsonDecode(details);
        if (decoded is Map && decoded['code'] is String) {
          return decoded['code'] as String;
        }
      } catch (_) {
        // The function returned plain text rather than JSON.
      }
    }
    if (error.status == 401) return 'unauthorized';
    if (error.status == 429) return 'rate_limited';
    if (error.status == 0) return 'offline';
    return 'ai_unavailable';
  }

  String _messageFor(String code, FunctionException error) {
    final details = error.details;
    if (details is Map && details['error'] is String) {
      return details['error'] as String;
    }
    switch (code) {
      case 'unauthorized':
        return 'Your session has expired. Please sign in again.';
      case 'rate_limited':
        return 'You have reached today’s AI limit. Please try again tomorrow.';
      case 'message_too_long':
        return 'Please keep messages under 2,000 characters.';
      case 'ai_consent_required':
        return 'Turn on AI features to use the AI coach.';
      case 'offline':
        return 'You appear to be offline. Showing a local suggestion instead.';
      case 'timeout':
        return 'The AI assistant took too long to respond.';
      default:
        return 'The AI assistant is unavailable right now.';
    }
  }
}

final aiRepositoryProvider = Provider<AiRepository>((ref) {
  final repo = AiRepository(
    Supabase.instance.client,
    ref.watch(jsonCacheProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});
