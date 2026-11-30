import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/json_cache.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../ai/data/ai_consent_repository.dart';
import '../../ai/data/ai_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../home/data/profile_providers.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../reviews/data/review_repository.dart';
import '../../reviews/domain/place_review.dart';
import '../../reviews/presentation/place_review_form.dart';
import '../../weather/data/weather_providers.dart';
import '../data/offline_visit_store.dart';
import '../data/visit_providers.dart';
import '../data/visit_repository.dart';
import '../domain/visit_models.dart';
import 'pss_questionnaire.dart';
import 'streak_popup.dart';
import 'visit_result_view.dart';

enum _Step { loading, pre, active, post, review, result, error }

/// One screen that walks through a whole visit:
/// before questions -> at the place -> after questions -> review -> result.
class VisitFlowScreen extends ConsumerStatefulWidget {
  const VisitFlowScreen({super.key, required this.space});

  final GreenSpace space;

  @override
  ConsumerState<VisitFlowScreen> createState() => _VisitFlowScreenState();
}

class _VisitFlowScreenState extends ConsumerState<VisitFlowScreen> {
  _Step _step = _Step.loading;
  ActiveVisit? _visit;
  List<int>? _postAnswers;

  /// The person's earlier review of this place (one per person), loaded when
  /// the review step opens so it starts filled in.
  PlaceReview? _existingReview;
  bool _reviewLoading = false;
  VisitResult? _result;
  bool _busy = false;
  bool _pendingSync = false;

  /// The AI coach's note about this visit (10.1), loaded after the result.
  String? _aiSummary;
  bool _aiSummaryLoading = false;
  Timer? _timer;
  Duration _elapsed = Duration.zero;

  VisitRepository get _repo => ref.read(visitRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _start() async {
    setState(() => _step = _Step.loading);
    try {
      final v = await _repo.startOrResume(widget.space);
      if (!mounted) return;
      ref.read(geofenceServiceProvider).setActivePlace(widget.space.id);
      ref
          .read(geofenceServiceProvider)
          .clearManualNavigationTarget(widget.space.id, visitStarted: true);
      setState(() {
        _visit = v;
        _step = v.hasPre ? _Step.active : _Step.pre;
      });
      if (v.hasPre) _startTimer();
    } catch (e) {
      logDebug('Start visit error: $e');
      if (mounted) setState(() => _step = _Step.error);
    }
  }

  void _startTimer() {
    _timer?.cancel();
    void tick() {
      final d = DateTime.now().difference(_visit!.entryTime);
      setState(() => _elapsed = d.isNegative ? Duration.zero : d);
    }

    tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) tick();
    });
  }

  Future<void> _submitPre(List<int> answers) async {
    setState(() => _busy = true);
    try {
      await _repo.savePreAssessment(_visit!.id, answers);
      if (!mounted) return;
      setState(() => _step = _Step.active);
      _startTimer();
    } catch (e) {
      logDebug('Save pre-assessment error: $e');
      _message('Could not save your answers. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submitPost(List<int> answers) {
    setState(() {
      _postAnswers = answers;
      _step = _Step.review;
      _reviewLoading = true;
    });
    unawaited(_loadExistingReview());
  }

  Future<void> _loadExistingReview() async {
    PlaceReview? existing;
    if (ref.read(isOnlineProvider)) {
      try {
        existing = await ref
            .read(reviewRepositoryProvider)
            .fetchMyReview(widget.space.id);
      } catch (e) {
        logDebug('Could not load the earlier review: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _existingReview = existing;
      _reviewLoading = false;
    });
  }

  /// The streak before this visit, from the last synced profile cache.
  Future<int> _previousStreak() async {
    final raw = await ref.read(jsonCacheProvider).read(CacheKeys.profile);
    final streak = raw is Map ? raw['streak_count'] : null;
    return streak is num ? streak.toInt() : 0;
  }

  /// Closes the visit with its quiet level and, when the person posted or
  /// updated their review, saves it (queued when the visit is still offline).
  /// "Keep old" passes no [review] and reuses the old quiet level.
  Future<void> _finish(int quietLevel, {ReviewInput? review}) async {
    setState(() => _busy = true);
    // Read these now: after an await the screen may already be gone, and the
    // visit still has to be closed everywhere even then.
    final container = ProviderScope.containerOf(context, listen: false);
    final store = ref.read(offlineVisitStoreProvider);
    final geofence = ref.read(geofenceServiceProvider);
    final reminders = ref.read(reminderSchedulerProvider);
    final reviews = ref.read(reviewRepositoryProvider);
    final placeId = widget.space.id;
    final visitId = _visit!.id;
    try {
      final prevStreak = await _previousStreak();
      // A visit started offline has a phone-only id, never a server one.
      final startedOffline = await store.find(visitId) != null;
      final r = await _repo.finishVisit(visitId, _postAnswers!, quietLevel);
      _timer?.cancel();
      // Still on the phone? Then the result is local and the queue will
      // upload the visit when the connection returns.
      final pending = await store.find(visitId) != null;
      if (review != null) {
        unawaited(
          _saveReview(
            reviews,
            container,
            placeId,
            review,
            visitId: startedOffline ? null : visitId,
            queueOnly: pending,
          ),
        );
      }
      container.invalidate(profileProvider); // refresh the streak on Home
      container.invalidate(dashboardProvider);
      geofence.onVisitClosed();
      container.invalidate(activeVisitProvider);
      // New visit history: today's streak reminder is no longer needed.
      unawaited(reminders.reschedule());
      if (!mounted) return;
      setState(() {
        _result = r;
        _pendingSync = pending;
        _step = _Step.result;
      });
      // Only for a visit the server has (the note is saved with it).
      if (!pending) unawaited(_loadAiSummary(r, visitId, quietLevel));
      // Celebrate only when the server confirmed a higher streak.
      if (!pending && r.streakCount > prevStreak && mounted) {
        await showStreakPopup(context, r.streakCount);
      }
    } catch (e) {
      logDebug('Finish visit error: $e');
      _message('Could not save your visit. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves the review, or keeps it on the phone when the visit is not on the
  /// server yet (or saving fails); the shell sends it after the next sync.
  static Future<void> _saveReview(
    ReviewRepository reviews,
    ProviderContainer container,
    String placeId,
    ReviewInput review, {
    required bool queueOnly,
    String? visitId,
  }) async {
    try {
      if (queueOnly) {
        await reviews.queue(placeId, review);
        return;
      }
      await reviews.save(placeId, review, visitId: visitId);
      container.invalidate(greenSpacesProvider); // new stars and counts
    } catch (e) {
      logDebug('Review not saved yet, keeping it on the phone: $e');
      try {
        await reviews.queue(placeId, review);
      } catch (e) {
        logDebug('Could not queue the review: $e');
      }
    }
  }

  /// Asks the AI coach for a short note about the finished visit, when the
  /// user allowed AI features. Any failure just means no note is shown.
  Future<void> _loadAiSummary(VisitResult r, String visitId, int rating) async {
    final ai = ref.read(aiRepositoryProvider);
    final consented = await ref
        .read(aiConsentProvider.future)
        .catchError((Object _) => false);
    if (!consented || !mounted) return;
    final w = ref.read(weatherProvider).value;
    setState(() => _aiSummaryLoading = true);
    final summary = await ai.summarizeVisit(
      visitId: visitId,
      placeName: widget.space.name,
      preScore: r.preScore,
      postScore: r.postScore,
      minutes: DateTime.now().difference(_visit!.entryTime).inMinutes,
      quietRating: rating,
      weather: w == null
          ? null
          : '${w.tempC.round()}°C, ${w.description.toLowerCase()}',
    );
    if (!mounted) return;
    setState(() {
      _aiSummary = summary;
      _aiSummaryLoading = false;
    });
  }

  Future<void> _cancelVisit() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this visit?'),
        content: const Text('Your answers for this visit will not be counted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel visit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final geofence = ref.read(geofenceServiceProvider);
    try {
      await _repo.abandonVisit(_visit!.id);
      geofence.onVisitClosed();
      container.invalidate(activeVisitProvider);
      if (mounted) context.pop();
    } catch (e) {
      logDebug('Abandon visit error: $e');
      _message('Could not cancel the visit. Please try again.');
    }
  }

  String _formatElapsed(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.space.name)),
      body: SafeArea(child: _buildStep()),
    );
  }

  Widget _buildStep() {
    switch (_step) {
      case _Step.loading:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppProgressIndicator.section(),
              SizedBox(height: 12),
              Text('Preparing your visit…'),
            ],
          ),
        );

      case _Step.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'Could not start your visit. Check your connection and try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _start, child: const Text('Try again')),
              ],
            ),
          ),
        );

      case _Step.pre:
        return PssQuestionnaire(
          title: 'Welcome to ${widget.space.name}',
          intro:
              'You have arrived. Answer 4 quick questions about how you '
              'feel right now. There are no right or wrong answers.',
          submitLabel: 'Start visit',
          busy: _busy,
          onSubmit: _submitPre,
        );

      case _Step.active:
        return _buildActive();

      case _Step.post:
        return PssQuestionnaire(
          title: 'How do you feel now?',
          intro:
              'Answer the same 4 questions again, based on how you feel '
              'right now.',
          submitLabel: 'Continue',
          onSubmit: _submitPost,
        );

      case _Step.review:
        if (_reviewLoading) {
          return const Center(child: AppProgressIndicator.section());
        }
        final existing = _existingReview;
        return PlaceReviewForm(
          placeName: widget.space.name,
          existing: existing,
          eyebrow: 'VISIT COMPLETE · ${_elapsed.inMinutes} MIN',
          busy: _busy,
          onSubmit: (input) => _finish(input.quietLevel, review: input),
          onKeepOld: existing == null
              ? null
              : () => _finish(existing.quietLevel),
        );

      case _Step.result:
        return VisitResultView(
          result: _result!,
          pendingSync: _pendingSync,
          aiSummary: _aiSummary,
          aiSummaryLoading: _aiSummaryLoading,
          onDone: () => context.pop(),
        );
    }
  }

  Widget _buildActive() {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.park, size: 64, color: scheme.primary),
          const SizedBox(height: 12),
          Text(
            'You are at ${widget.space.name}',
            textAlign: TextAlign.center,
            style: textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          Text(
            _formatElapsed(_elapsed),
            style: textTheme.displayMedium?.copyWith(
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const Text('time spent here'),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'While you are here',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('\u2022 Take a few slow, deep breaths.'),
                  const Text(
                    '\u2022 Notice 5 things you can see and 4 you can hear.',
                  ),
                  const Text('\u2022 Put your phone away for a few minutes.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/activities/breathing'),
                  icon: const Icon(Icons.air),
                  label: const Text('Breathing'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/activities/grounding'),
                  icon: const Icon(Icons.spa),
                  label: const Text('Grounding'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => setState(() => _step = _Step.post),
            child: const Text('End visit'),
          ),
          TextButton(
            onPressed: _cancelVisit,
            child: const Text('Cancel visit'),
          ),
        ],
      ),
    );
  }
}
