import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../weather/data/weather_providers.dart';
import '../domain/ai_message.dart';
import '../domain/ai_safety.dart';
import 'ai_repository.dart';

class AiChatState {
  const AiChatState({
    this.messages = const [],
    this.loading = true,
    this.sending = false,
    this.error,
    this.crisis = false,
    this.consentRequired = false,
  });

  final List<AiMessage> messages;
  final bool loading;
  final bool sending;
  final String? error;
  final bool crisis;

  /// The AI service refused because the user has not allowed AI features.
  final bool consentRequired;

  AiChatState copyWith({
    List<AiMessage>? messages,
    bool? loading,
    bool? sending,
    String? error,
    bool clearError = false,
    bool? crisis,
    bool? consentRequired,
  }) {
    return AiChatState(
      messages: messages ?? this.messages,
      loading: loading ?? this.loading,
      sending: sending ?? this.sending,
      error: clearError ? null : (error ?? this.error),
      crisis: crisis ?? this.crisis,
      consentRequired: consentRequired ?? this.consentRequired,
    );
  }
}

final aiChatControllerProvider =
    NotifierProvider.autoDispose<AiChatController, AiChatState>(
      AiChatController.new,
    );

class AiChatController extends Notifier<AiChatState> {
  bool _disposed = false;
  bool _hasLocalChanges = false;

  AiRepository get _repo => ref.read(aiRepositoryProvider);

  @override
  AiChatState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    Future.microtask(_loadHistory);
    return const AiChatState();
  }

  Future<void> _loadHistory() async {
    final cached = await _repo.loadCachedHistory();
    if (_disposed) return;
    if (_hasLocalChanges) {
      state = state.copyWith(loading: false);
      return;
    }
    if (cached.isNotEmpty) {
      state = state.copyWith(messages: cached, loading: false);
    }

    final history = await _repo.fetchHistory();
    if (_disposed || _hasLocalChanges) return;
    state = state.copyWith(messages: history, loading: false, clearError: true);
  }

  /// Returns true when a reply (real or local fallback) was added.
  /// Returns false when the message should stay in the input for a retry.
  Future<bool> send(String raw, {Future<List<String>>? nearbyFuture}) async {
    final text = raw.trim();
    if (text.isEmpty || state.sending) return false;

    _hasLocalChanges = true;
    final stamp = DateTime.now();
    final userMessage = AiMessage.local(
      role: AiRole.user,
      content: text,
      createdAt: stamp,
    );

    if (AiSafety.isCrisis(text)) {
      final reply = AiMessage.local(
        role: AiRole.assistant,
        content: AiSafety.crisisReply,
        createdAt: stamp.add(const Duration(milliseconds: 1)),
      );
      state = state.copyWith(
        messages: [...state.messages, userMessage, reply],
        sending: false,
        crisis: true,
        clearError: true,
      );
      await _repo.cacheMessages(state.messages);
      return true;
    }

    state = state.copyWith(
      messages: [...state.messages, userMessage],
      sending: true,
      crisis: false,
      clearError: true,
    );

    try {
      var nearby = const <String>[];
      if (nearbyFuture != null) {
        try {
          nearby = await nearbyFuture;
        } catch (_) {
          // Nearby context is optional; a failure should not block the chat.
        }
      }
      if (_disposed) return false;

      final reply = await _repo.sendMessage(
        text,
        nearby: nearby,
        weather: _weatherText(),
      );
      if (_disposed) return false;

      final withoutOptimistic = state.messages
          .where((message) => message.id != userMessage.id)
          .toList();
      if (reply.messages.isNotEmpty) {
        state = state.copyWith(
          messages: [...withoutOptimistic, ...reply.messages],
          sending: false,
          crisis: reply.crisis,
          clearError: true,
        );
      } else {
        final stamp = DateTime.now();
        final assistant = AiMessage(
          id: 'server:${stamp.microsecondsSinceEpoch}',
          role: AiRole.assistant,
          content: reply.reply,
          createdAt: stamp,
          action: reply.action,
        );
        state = state.copyWith(
          messages: [...state.messages, assistant],
          sending: false,
          crisis: reply.crisis,
          clearError: true,
        );
      }
      await _repo.cacheMessages(state.messages);
      return true;
    } on AiException catch (e) {
      if (_disposed) return false;
      if (e.canUseFallback) {
        final fallback = AiMessage.local(
          role: AiRole.assistant,
          content: AiSafety.fallbackReply(text),
          createdAt: DateTime.now(),
          isLocalFallback: true,
          action: AiSafety.fallbackAction(text),
        );
        state = state.copyWith(
          messages: [...state.messages, fallback],
          sending: false,
          clearError: true,
        );
        await _repo.cacheMessages(state.messages);
        return true;
      }

      // Keep the original text in the composer so the user can try again.
      state = state.copyWith(
        messages: state.messages
            .where((message) => message.id != userMessage.id)
            .toList(),
        sending: false,
        error: e.message,
        consentRequired: e.code == 'ai_consent_required',
      );
      return false;
    } catch (e) {
      if (_disposed) return false;
      state = state.copyWith(
        messages: state.messages
            .where((message) => message.id != userMessage.id)
            .toList(),
        sending: false,
        error: 'The AI assistant is unavailable right now.',
      );
      return false;
    }
  }

  /// Messages the assistant wrote first while the chat was open.
  Future<void> addArrived(List<AiMessage> messages) async {
    if (_disposed || messages.isEmpty) return;
    final known = {for (final m in state.messages) m.id};
    final fresh = [
      for (final m in messages)
        if (!known.contains(m.id)) m,
    ];
    if (fresh.isEmpty) return;
    _hasLocalChanges = true;
    state = state.copyWith(
      messages: [...state.messages, ...fresh]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
    );
    await _repo.cacheMessages(state.messages);
  }

  void clearError() {
    state = state.copyWith(clearError: true, consentRequired: false);
  }

  /// Current weather as short text for the coach, if Home already loaded it.
  String? _weatherText() {
    final w = ref.read(weatherProvider).value;
    if (w == null) return null;
    // Enough for the assistant to judge heat, sun and rain.
    return '${w.tempC.round()}°C, ${w.description.toLowerCase()}, '
        'humidity ${w.humidity}%, UV index ${w.uvIndex.round()}, '
        'rain ${w.precipitationMm.toStringAsFixed(1)} mm';
  }

  Future<void> addActivityFollowUp({
    required AiAction action,
    required bool completed,
  }) async {
    if (_disposed) return;
    _hasLocalChanges = true;
    final message = AiMessage.local(
      role: AiRole.assistant,
      content: AiSafety.activityFollowUp(action, completed: completed),
    );
    state = state.copyWith(
      messages: [...state.messages, message],
      crisis: false,
      clearError: true,
    );
    await _repo.cacheMessages(state.messages);
  }
}
