import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/legal.dart';
import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../activities/data/activity_repository.dart';
import '../../activities/domain/activity_models.dart';
import '../../auth/data/consent_repository.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../data/ai_consent_repository.dart';
import '../data/ai_inbox.dart';
import '../data/ai_providers.dart';
import '../domain/ai_message.dart';
import '../domain/ai_safety.dart';
import 'ai_assets.dart';

/// Full-screen conversation with the EcoWell AI coach.
class AiChatScreen extends ConsumerStatefulWidget {
  const AiChatScreen({super.key, this.initialMessage});

  /// Sent once when the chat opens, e.g. a question from the app tour.
  final String? initialMessage;

  @override
  ConsumerState<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends ConsumerState<AiChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// "Not now" on the Consent B card hides it until the next visit here.
  bool _offCardDismissed = false;

  /// The message whose quick replies the user closed with "Not now".
  String? _repliesClosedFor;

  late final AiInbox _inbox;
  StreamSubscription<List<AiMessage>>? _arrivalSub;

  @override
  void initState() {
    super.initState();
    // Everything is read once the chat shows; messages the assistant writes
    // while it is open are added here instead of popping out of the bubble.
    _inbox = ref.read(aiInboxProvider);
    _inbox.chatOpened();
    _arrivalSub = _inbox.forChat.listen(
      (m) => ref.read(aiChatControllerProvider.notifier).addArrived(m),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  /// The one-time notice first, then the question the chat was opened with.
  Future<void> _start() async {
    await _showAiNoticeOnce();
    final message = widget.initialMessage;
    if (message != null && mounted) await _send(message);
  }

  /// First time the assistant opens with Consent B on: a short notice of
  /// what is sent where, shown once (profiles.consent_b_notice_seen).
  Future<void> _showAiNoticeOnce() async {
    try {
      // Straight from the repository: reading the auto-disposed provider
      // here could have it thrown away while it was still loading.
      final repo = ref.read(consentRepositoryProvider);
      final state = await repo.load();
      if (state == null || !state.ai || state.aiNoticeSeen || !mounted) {
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.auto_awesome_outlined),
          title: const Text('Before you chat'),
          content: const Text(
            'Your messages, stress scores, visit history and the weather '
            'near you are sent to Google Gemini to write replies.\n\n'
            'The assistant is not a doctor. If you feel distressed or '
            'unsafe, call 911 or the NCMH Crisis Hotline 1553.\n\n'
            'Turn this off any time in Profile and Settings.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      await repo.markAiNoticeSeen();
      if (mounted) ref.invalidate(consentStateProvider);
    } catch (e) {
      logDebug('AI notice skipped: $e');
    }
  }

  static const _quickPrompts = [
    'I feel stressed today',
    'Suggest a quiet place near me',
    'Help me calm down',
    'I need a short break',
  ];

  @override
  void dispose() {
    _arrivalSub?.cancel();
    _inbox.chatClosed();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// "Take me there": directions to the place the assistant suggested.
  Future<void> _openPlace(String placeId) async {
    try {
      final spaces = await ref.read(greenSpacesProvider.future);
      final match = spaces.where((s) => s.id == placeId);
      if (!mounted) return;
      if (match.isEmpty) {
        await context.push('/location/$placeId');
      } else {
        await context.push('/navigate', extra: match.first);
      }
    } catch (e) {
      logDebug('Could not open the suggested place: $e');
    }
  }

  /// Quick replies under the newest message, when the assistant wrote it
  /// first and nothing was said after it: its exercise, "Take me there",
  /// the replies it suggested, and "Not now".
  List<_QuickReply> _quickReplies(List<AiMessage> messages) {
    if (messages.isEmpty) return const [];
    final last = messages.last;
    if (last.isUser || last.kind == null || _repliesClosedFor == last.id) {
      return const [];
    }
    final action = last.action;
    final placeId = last.placeId;
    final out = <_QuickReply>[
      if (action != null)
        _QuickReply(
          action == AiAction.breathing ? 'Start breathing' : 'Start grounding',
          () => _startAction(action),
        ),
      if (placeId != null)
        _QuickReply('Take me there', () => _openPlace(placeId)),
      for (final r in last.replies) _QuickReply(r, () => _send(r)),
    ];
    if (out.isEmpty) return const [];
    return [
      ...out,
      _QuickReply('Not now', () => setState(() => _repliesClosedFor = last.id)),
    ];
  }

  Future<List<String>> _nearbyContext() async {
    try {
      final spaces = await ref
          .read(greenSpacesProvider.future)
          .timeout(const Duration(seconds: 1));
      if (spaces.isEmpty) return const [];

      final position = await LocationService.positionIfPermitted().timeout(
        const Duration(seconds: 1),
      );
      final ordered = [...spaces];
      if (position != null) {
        ordered.sort((a, b) {
          final distanceA = Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            a.lat,
            a.lng,
          );
          final distanceB = Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            b.lat,
            b.lng,
          );
          return distanceA.compareTo(distanceB);
        });
      }
      // "Mati Baywalk Park (Park, 1.2 km away, quiet 4.3/5)": the assistant
      // uses the distance and quiet score to pick one place to suggest.
      String describe(GreenSpace space) {
        final parts = [space.categoryLabel];
        if (position != null) {
          final meters = Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            space.lat,
            space.lng,
          );
          parts.add('${formatDistance(meters)} away');
        }
        final quiet = space.quietScoreAvg;
        if (quiet != null) parts.add('quiet ${quiet.toStringAsFixed(1)}/5');
        return '${space.name} (${parts.join(', ')})';
      }

      return [for (final space in ordered.take(5)) describe(space)];
    } catch (e) {
      // Nearby places are optional context; the chat works without them.
      logDebug('Nearby places for the AI coach failed: $e');
      return const [];
    }
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;
    if (preset == null) _input.clear();

    final ok = await ref
        .read(aiChatControllerProvider.notifier)
        .send(text, nearbyFuture: _nearbyContext());

    if (!ok && mounted && preset == null) {
      _input.text = text;
      _input.selection = TextSelection.collapsed(offset: text.length);
    }
  }

  Future<void> _startAction(AiAction action) async {
    final type = action == AiAction.breathing ? 'breathing' : 'grounding';
    bool? completed;
    try {
      final activities = await ref.read(activitiesByTypeProvider(type).future);
      if (!mounted) return;
      if (activities.isNotEmpty) {
        completed =
            await context.push<bool>('/activity', extra: activities.first) ==
            true;
      } else {
        completed = await _openActivityList(type);
      }
    } catch (e) {
      logDebug('Could not load $type activity: $e');
      if (mounted) {
        completed = await _openActivityList(type);
      }
    }
    if (mounted && completed != null) {
      await ref
          .read(aiChatControllerProvider.notifier)
          .addActivityFollowUp(action: action, completed: completed);
    }
  }

  Future<bool?> _openActivityList(String type) async {
    final outcome = await context.push<ActivityRunOutcome>(
      '/activities/$type',
      extra: true,
    );
    return switch (outcome) {
      ActivityRunOutcome.completed => true,
      ActivityRunOutcome.exitedEarly => false,
      null => null,
    };
  }

  /// The list is built from the bottom up (reverse), so the newest message
  /// is at offset 0. It stays above the keyboard on its own; this only
  /// brings it back when the user had scrolled up.
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(aiChatControllerProvider);
    // Watched here, every build, never inside an `if`: Riverpod keeps a
    // conditional watch half-connected, so the card did not appear and
    // closing the screen crashed.
    final aiOff = ref.watch(aiConsentProvider).value == false;
    final showConsentCard =
        chat.consentRequired || (aiOff && !_offCardDismissed);
    ref.listen<AiChatState>(aiChatControllerProvider, (previous, next) {
      if (previous == null ||
          previous.messages.length != next.messages.length ||
          previous.sending != next.sending) {
        _scrollToBottom();
      }
    });

    return Scaffold(
      backgroundColor: context.eco.background,
      appBar: AppBar(
        backgroundColor: context.eco.surface,
        foregroundColor: context.eco.textPrimary,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: const _ChatTitle(),
      ),
      body: Column(
        children: [
          const _DisclaimerBar(),
          // Consent B off: offered up front, and nothing is sent until the
          // user turns it on (the server refuses too).
          if (showConsentCard)
            _AiConsentCard(
              onNotNow: () => setState(() => _offCardDismissed = true),
            )
          else if (chat.error != null)
            _ErrorBar(
              message: chat.error!,
              onClose: () =>
                  ref.read(aiChatControllerProvider.notifier).clearError(),
            ),
          Expanded(
            child: chat.loading && chat.messages.isEmpty
                ? const ChatSkeleton()
                : chat.messages.isEmpty
                ? _EmptyChat(prompts: _quickPrompts, onPrompt: _send)
                : ListView.builder(
                    controller: _scroll,
                    // Bottom-up like a messaging app: when the keyboard
                    // opens and the list gets shorter, the newest messages
                    // stay in view instead of sliding under the keyboard.
                    reverse: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      Responsive.horizontalPadding(context),
                      16,
                      Responsive.horizontalPadding(context),
                      16,
                    ),
                    itemCount: chat.messages.length + (chat.sending ? 1 : 0),
                    itemBuilder: (context, reversedIndex) {
                      // Index 0 is the bottom of the list (the newest).
                      final total =
                          chat.messages.length + (chat.sending ? 1 : 0);
                      final index = total - 1 - reversedIndex;
                      if (index == chat.messages.length) {
                        return const _TypingBubble();
                      }
                      final message = chat.messages[index];
                      final before = index > 0
                          ? chat.messages[index - 1]
                          : null;
                      return _MessageBubble(
                        message: message,
                        onAction: _startAction,
                        // The score card above the first message of a
                        // stress check batch.
                        showCheck:
                            message.check != null &&
                            !(before?.kind == AiMessageKind.stressCheck &&
                                before?.check != null),
                        onPlace: _openPlace,
                      );
                    },
                  ),
          ),
          if (chat.crisis) const _CrisisCard(),
          _QuickReplies(replies: _quickReplies(chat.messages)),
          _Composer(controller: _input, sending: chat.sending, onSend: _send),
        ],
      ),
    );
  }
}

class _ChatTitle extends StatelessWidget {
  const _ChatTitle();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const _AiAvatar(size: 40, shadow: true),
        const SizedBox(width: 10),
        // Flexible + ellipsis: no overflow on narrow phones or large text.
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'EcoWell AI',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              Text(
                'Your wellness companion',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.eco.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AiAvatar extends StatelessWidget {
  const _AiAvatar({this.size = 32, this.shadow = false});

  final double size;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    Widget image() => Image.asset(
      AiAssets.avatar,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.auto_awesome,
        color: context.eco.accent,
        size: size * 0.6,
      ),
    );

    if (!shadow) return image();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: Offset(0, size * 0.04),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: size * 0.06,
                sigmaY: size * 0.06,
              ),
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  AppColors.forestDark.withValues(alpha: 0.24),
                  BlendMode.srcIn,
                ),
                child: image(),
              ),
            ),
          ),
          image(),
        ],
      ),
    );
  }
}

class _DisclaimerBar extends StatelessWidget {
  const _DisclaimerBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.eco.mintLight,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 16,
            color: context.eco.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AiSafety.disclaimer,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.eco.textSecondary,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.eco.orangeLight,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline,
            size: 18,
            color: AppColors.streakCoral,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.eco.textPrimary),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Dismiss',
          ),
        ],
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.prompts, required this.onPrompt});

  final List<String> prompts;
  final ValueChanged<String> onPrompt;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        24,
        Responsive.horizontalPadding(context),
        24,
      ),
      children: [
        const Center(child: _AiAvatar(size: 88, shadow: true)),
        const SizedBox(height: 16),
        Text(
          'Hi, I’m here to listen.',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Ask about stress, sleep, motivation, or finding a quiet green '
          'space. I can also suggest a breathing or grounding exercise.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: context.eco.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final prompt in prompts)
              ActionChip(
                avatar: const Icon(Icons.chat_bubble_outline, size: 16),
                label: Text(prompt),
                onPressed: () => onPrompt(prompt),
              ),
          ],
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.onAction,
    this.showCheck = false,
    this.onPlace,
  });

  final AiMessage message;
  final ValueChanged<AiAction> onAction;

  /// Show the stress check score card above this message.
  final bool showCheck;

  /// Opens directions to the place the assistant suggested.
  final ValueChanged<String>? onPlace;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.78;

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: isUser ? AppColors.primaryButtonGradient : null,
        color: isUser ? null : context.eco.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(isUser ? 16 : 4),
          bottomRight: Radius.circular(isUser ? 4 : 16),
        ),
        border: isUser ? null : Border.all(color: context.eco.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message.content,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isUser ? Colors.white : context.eco.textPrimary,
              height: 1.4,
            ),
          ),
          // A message written first gets its exercise as a quick reply.
          if (!isUser && message.action != null && message.kind == null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => onAction(message.action!),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              icon: Icon(
                message.action == AiAction.breathing ? Icons.air : Icons.spa,
                size: 18,
              ),
              label: Text(
                message.action == AiAction.breathing
                    ? 'Start breathing exercise'
                    : 'Start grounding exercise',
              ),
            ),
          ],
          if (!isUser && message.isLocalFallback) ...[
            const SizedBox(height: 6),
            Text(
              'Local suggestion',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.eco.textTertiary,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );

    final check = message.check;
    final placeId = message.placeId;
    final row = Row(
      mainAxisAlignment: isUser
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!isUser) ...[const _AiAvatar(size: 34), const SizedBox(width: 8)],
        Flexible(child: bubble),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCheck && check != null)
            Padding(
              padding: const EdgeInsets.only(left: 42, bottom: 8),
              child: _CheckCard(check: check, at: message.createdAt),
            ),
          row,
          if (!isUser && placeId != null && onPlace != null)
            Padding(
              padding: const EdgeInsets.only(left: 42, top: 8),
              child: _PlaceCard(
                placeId: placeId,
                fallbackName: message.placeName ?? 'Suggested place',
                onDirections: () => onPlace!(placeId),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          const _AiAvatar(size: 34),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: context.eco.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.eco.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(
                  'Thinking…',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.eco.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CrisisCard extends StatelessWidget {
  const _CrisisCard();

  Future<void> _call(BuildContext context, String phone) async {
    final opened = await launchUrl(
      Uri(scheme: 'tel', path: phone),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open the dialer for $phone.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.eco.orangeLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.streakOrange.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.favorite_outline, color: AppColors.streakCoral),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'You deserve immediate support',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'If you are in danger, call 911. You can also reach a crisis '
            'hotline below.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.eco.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final resource in AiSafety.crisisResources)
                OutlinedButton.icon(
                  onPressed: () => _call(context, resource.phone),
                  icon: const Icon(Icons.phone_outlined, size: 16),
                  label: Text(
                    resource.phone == '911' ? 'Call 911' : resource.label,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final Future<void> Function([String? preset]) onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.eco.surface,
        border: Border(top: BorderSide(color: context.eco.cardBorder)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: 'Ask about stress, sleep, or a nearby place…',
                  filled: true,
                  fillColor: context.eco.inputFill,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: context.eco.inputBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: context.eco.inputBorder),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 46,
              height: 46,
              child: IconButton.filled(
                onPressed: sending ? null : () => onSend(),
                tooltip: 'Send',
                icon: sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the AI service refused because AI features are off
/// (Optional Consent B). Turning them on here is the same as in Settings.
class _AiConsentCard extends ConsumerStatefulWidget {
  const _AiConsentCard({required this.onNotNow});

  final VoidCallback onNotNow;

  @override
  ConsumerState<_AiConsentCard> createState() => _AiConsentCardState();
}

class _AiConsentCardState extends ConsumerState<_AiConsentCard> {
  bool _saving = false;

  Future<void> _turnOn() async {
    setState(() => _saving = true);
    final repo = ref.read(aiConsentRepositoryProvider);
    final chat = ref.read(aiChatControllerProvider.notifier);
    try {
      await repo.set(allowed: true);
      ref
        ..invalidate(aiConsentProvider)
        ..invalidate(consentStateProvider);
      chat.clearError();
    } catch (e) {
      logDebug('Could not save AI consent: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The AI Assistant is off',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'Nothing is sent to Google Gemini unless you allow it.\n\n'
            '$kConsentBTitle. $kConsentBText',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton(
                onPressed: _saving ? null : _turnOn,
                child: Text(_saving ? 'Saving…' : 'Turn on'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _saving
                    ? null
                    : () {
                        ref.read(aiChatControllerProvider.notifier).clearError();
                        widget.onNotNow();
                      },
                child: const Text('Not now'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}


/// "Stress check · Moderate", the time and "your usual: 6", above the
/// assistant's message about a stress check.
class _CheckCard extends StatelessWidget {
  const _CheckCard({required this.check, required this.at});

  final Map<String, dynamic> check;
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final score = (check['score'] as num?)?.toInt() ?? 0;
    final level = '${check['level'] ?? ''}';
    final usual = (check['usual'] as num?)?.toInt();
    final ring = switch (level) {
      'Low' => AppColors.primaryGreen,
      'High' => eco.warningText,
      _ => const Color(0xFFC98A2B),
    };
    final time = TimeOfDay.fromDateTime(at).format(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ring.withValues(alpha: 0.45), width: 4),
            ),
            child: Text(
              '$score',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Stress check · $level',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: eco.textPrimary,
                ),
              ),
              Text(
                usual == null ? time : '$time · your usual: $usual',
                style: TextStyle(fontSize: 11.5, color: eco.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The place the assistant suggested: photo, name, distance and quiet, and
/// "Get directions".
class _PlaceCard extends ConsumerWidget {
  const _PlaceCard({
    required this.placeId,
    required this.fallbackName,
    required this.onDirections,
  });

  final String placeId;
  final String fallbackName;
  final VoidCallback onDirections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final spaces = ref.watch(greenSpacesProvider).value ?? const [];
    final match = spaces.where((s) => s.id == placeId);
    final space = match.isEmpty ? null : match.first;
    final position = ref.watch(userPositionProvider).value;
    final meta = <String>[
      if (space != null && position != null)
        formatDistance(
          Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            space.lat,
            space.lng,
          ),
        ),
      if (space?.quietScoreAvg != null)
        'Quiet ${space!.quietScoreAvg!.toStringAsFixed(1)}',
    ];
    final photo = (space?.photoUrl ?? '').trim();
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.7,
      ),
      child: Material(
        color: eco.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: eco.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photo.isNotEmpty)
              Image.network(
                photo,
                height: 96,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    space?.name ?? fallbackName,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta.join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        color: eco.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onDirections,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Get directions'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickReply {
  const _QuickReply(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
}

/// The quick replies above the message box.
class _QuickReplies extends StatelessWidget {
  const _QuickReplies({required this.replies});

  final List<_QuickReply> replies;

  @override
  Widget build(BuildContext context) {
    if (replies.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: context.eco.surface,
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            for (final r in replies) ...[
              OutlinedButton(
                onPressed: r.onTap,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryGreen,
                  side: const BorderSide(
                    color: AppColors.primaryGreen,
                    width: 1.5,
                  ),
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(r.label),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}
