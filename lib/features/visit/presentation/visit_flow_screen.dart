import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/offline/json_cache.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../ai/data/ai_consent_repository.dart';
import '../../ai/data/ai_repository.dart';
import '../../community/domain/post_attachment.dart';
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
import '../data/visit_sync_service.dart';
import '../data/visit_times_store.dart';
import '../domain/visit_models.dart';
import '../domain/visit_timing.dart';
import 'pss_questionnaire.dart';
import 'visit_active_view.dart';
import 'visit_baseline_view.dart';
import 'visit_complete_view.dart';
import 'visit_result_view.dart';
import 'visit_scene.dart';

enum _Step {
  loading,
  pre,
  baseline,
  active,
  post,
  review,
  result,
  complete,
  error,
}

/// One screen that walks through a whole visit:
/// before questions -> starting point -> at the place -> after questions ->
/// review -> stress result -> visit complete.
/// Each step slides and fades into the next over the same nature look.
class VisitFlowScreen extends ConsumerStatefulWidget {
  const VisitFlowScreen({super.key, required this.space});

  final GreenSpace space;

  @override
  ConsumerState<VisitFlowScreen> createState() => _VisitFlowScreenState();
}

class _VisitFlowScreenState extends ConsumerState<VisitFlowScreen> {
  _Step _step = _Step.loading;
  ActiveVisit? _visit;
  List<int>? _preAnswers;
  List<int>? _postAnswers;

  /// Whole minutes at the place, kept when the visit is finished.
  int _visitMinutes = 0;

  /// When the visit ended: the End visit tap. The time in nature runs from
  /// the Start tap to this moment.
  DateTime? _endTime;

  /// The server confirmed a higher streak: the completion screen celebrates.
  bool _streakGrew = false;

  /// The person's earlier review of this place (one per person), loaded when
  /// the review step opens so it starts filled in.
  PlaceReview? _existingReview;
  bool _reviewLoading = false;
  VisitResult? _result;
  bool _busy = false;
  bool _pendingSync = false;

  /// Started offline: the visit's id here is the phone's, not the server's,
  /// so it cannot be attached to a post.
  bool _startedOffline = false;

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
    final repo = _repo;
    final times = ref.read(visitTimesStoreProvider);
    try {
      final v = await repo.startOrResume(widget.space);
      // Start already tapped on this visit (the app was closed meanwhile)?
      final startedAt = v.hasPre ? await times.startedAt(v.id) : null;
      if (!mounted) return;
      ref.read(geofenceServiceProvider).setActivePlace(widget.space.id);
      ref
          .read(geofenceServiceProvider)
          .clearManualNavigationTarget(widget.space.id, visitStarted: true);
      if (startedAt != null) {
        // The clock goes on from the Start tap.
        setState(() {
          _visit = v.startedAt(startedAt);
          _step = _Step.active;
        });
        _startTimer();
      } else if (v.hasPre && v.preAnswers != null) {
        // Answered the first questions but never tapped Start.
        setState(() {
          _visit = v;
          _preAnswers = v.preAnswers;
          _step = _Step.baseline;
        });
      } else if (v.hasPre) {
        // Answers not known here: start the clock now.
        setState(() => _visit = v);
        _beginVisit();
      } else {
        setState(() {
          _visit = v;
          _step = _Step.pre;
        });
      }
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

  /// Start: the time in nature begins now. Saved on the phone (so a
  /// reopened visit continues its clock) and on the visit itself.
  void _beginVisit() {
    final now = DateTime.now();
    final visit = _visit!.startedAt(now);
    unawaited(ref.read(visitTimesStoreProvider).markStarted(visit.id, now));
    unawaited(
      _repo.markStarted(visit.id, now).catchError((Object e) {
        // The finish sends the start time again.
        logDebug('Could not save the visit start yet: $e');
      }),
    );
    setState(() {
      _visit = visit;
      _step = _Step.active;
    });
    _startTimer();
  }

  /// End visit: the time in nature stops now. The after-visit questions and
  /// the review do not count.
  void _endVisit() {
    final entry = _visit!.entryTime;
    final end = visitEndTime(entry: entry, endTapped: DateTime.now());
    _timer?.cancel();
    setState(() {
      _endTime = end;
      _elapsed = end.difference(entry);
      _visitMinutes = _elapsed.inMinutes;
      _step = _Step.post;
    });
  }

  Future<void> _submitPre(List<int> answers) async {
    setState(() => _busy = true);
    try {
      await _repo.savePreAssessment(_visit!.id, answers);
      if (!mounted) return;
      setState(() {
        _preAnswers = answers;
        _step = _Step.baseline;
      });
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
    final times = ref.read(visitTimesStoreProvider);
    final sync = ref.read(visitSyncServiceProvider);
    final repo = _repo;
    final placeId = widget.space.id;
    final visitId = _visit!.id;
    final entryTime = _visit!.entryTime;
    final exitTime =
        _endTime ?? visitEndTime(entry: entryTime, endTapped: DateTime.now());
    try {
      final prevStreak = await _previousStreak();
      // A visit started offline has a phone-only id, never a server one.
      final startedOffline = await store.find(visitId) != null;
      final r = await repo.finishVisit(
        visitId,
        _postAnswers!,
        quietLevel,
        entryTime: entryTime,
        exitTime: exitTime,
      );
      _timer?.cancel();
      _visitMinutes = exitTime.difference(entryTime).inMinutes;
      // Keep when the user arrived (and left, if they already did) for
      // the visit's details; a later departure is added by the shell.
      unawaited(
        times
            .keepPlaceTimes(
              visitId: visitId,
              placeId: placeId,
              entry: entryTime,
              end: exitTime,
            )
            .then((_) => sync.sendPlaceTimes())
            .catchError((Object e) => logDebug('Visit place times: $e')),
      );
      unawaited(times.clearStarted(visitId));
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
        _startedOffline = startedOffline;
        // Celebrate only when the server confirmed a higher streak.
        _streakGrew = !pending && r.streakCount > prevStreak;
        _step = _Step.result;
      });
      // Only for a visit the server has (the note is saved with it).
      if (!pending) unawaited(_loadAiSummary(r, visitId, quietLevel));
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
      minutes: _visitMinutes,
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
    final times = ref.read(visitTimesStoreProvider);
    try {
      await _repo.abandonVisit(_visit!.id);
      unawaited(times.clear(widget.space.id));
      unawaited(times.clearStarted(_visit!.id));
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
    final eco = context.eco;
    return Scaffold(
      backgroundColor: eco.background,
      // The nature scene runs under the app bar.
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(widget.space.name),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: eco.greenInk,
        automaticallyImplyLeading: _step != _Step.complete,
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(_step), child: _buildStep()),
      ),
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
          eyebrow: 'Before your visit',
          title: 'Welcome to ${widget.space.name}',
          intro:
              'Answer 4 quick questions about how you feel right now. '
              'There are no right or wrong answers.',
          submitLabel: 'Continue',
          busy: _busy,
          onSubmit: _submitPre,
        );

      case _Step.baseline:
        return VisitBaselineView(
          placeName: widget.space.name,
          preAnswers: _preAnswers!,
          onStart: _beginVisit,
        );

      case _Step.active:
        return VisitActiveView(
          placeName: widget.space.name,
          elapsed: _formatElapsed(_elapsed),
          onEnd: _endVisit,
          onCancel: _cancelVisit,
        );

      case _Step.post:
        return PssQuestionnaire(
          eyebrow: 'After your visit',
          title: 'How do you feel now?',
          intro:
              'Answer the same 4 questions again, based on how you feel '
              'right now.',
          submitLabel: 'Continue',
          evening: true,
          onSubmit: _submitPost,
        );

      case _Step.review:
        if (_reviewLoading) {
          return const Center(child: AppProgressIndicator.section());
        }
        final existing = _existingReview;
        final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
        return Stack(
          children: [
            NatureScene(height: top + 110, evening: true),
            Padding(
              padding: EdgeInsets.fromLTRB(12, top + 16, 12, 0),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                child: ColoredBox(
                  color: context.eco.surface,
                  child: PlaceReviewForm(
                    placeName: widget.space.name,
                    existing: existing,
                    eyebrow:
                        'VISIT COMPLETE · ${_elapsed.inMinutes} MIN',
                    busy: _busy,
                    onSubmit: (input) =>
                        _finish(input.quietLevel, review: input),
                    onKeepOld: existing == null
                        ? null
                        : () => _finish(existing.quietLevel),
                  ),
                ),
              ),
            ),
          ],
        );

      case _Step.result:
        return VisitResultView(
          result: _result!,
          pendingSync: _pendingSync,
          aiSummary: _aiSummary,
          aiSummaryLoading: _aiSummaryLoading,
          onContinue: () => setState(() => _step = _Step.complete),
        );

      case _Step.complete:
        return VisitCompleteView(
          result: _result!,
          minutes: _visitMinutes,
          streakGrew: _streakGrew,
          onDone: () => context.pop(),
          // Only a visit the server has, under this id, can be posted.
          onShare: _pendingSync || _startedOffline
              ? null
              : () => context.pushReplacement(
                  '/post/new',
                  extra: VisitAttachment(
                    visitId: _visit!.id,
                    placeId: widget.space.id,
                    place: widget.space,
                    entryTime: _visit!.entryTime,
                    minutes: _visitMinutes,
                    reduction: _result!.stressReductionScore,
                  ),
                ),
        );
    }
  }
}
