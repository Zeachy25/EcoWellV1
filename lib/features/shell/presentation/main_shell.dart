import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/services/arrival_alert.dart';
import '../../../core/services/location_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../../shared/widgets/offline_strip.dart';
import '../../ai/data/ai_inbox.dart';
import '../../ai/presentation/ai_chat_head.dart';
import '../../auth/data/consent_repository.dart';
import '../../auth/presentation/consent_screen.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../../explore/presentation/explore_screen.dart';
import '../../geofence/data/geofence_providers.dart';
import '../../geofence/data/geofence_service.dart';
import '../../home/data/home_greeting_status.dart';
import '../../home/data/profile_providers.dart';
import '../../home/presentation/home_screen.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../map/presentation/map_screen.dart';
import '../../notifications/data/notifications_controller.dart';
import '../../notifications/domain/app_notification.dart';
import '../../notifications/presentation/notification_alert.dart';
import '../../notifications/presentation/open_notification.dart';
import '../../reminders/data/reminder_scheduler.dart';
import '../../reviews/data/review_repository.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/data/run_sync_service.dart';
import '../../stress/data/stress_repository.dart';
import '../../tutorial/data/tour_request.dart';
import '../../tutorial/data/tutorial_storage.dart';
import '../../tutorial/presentation/ai_guide.dart';
import '../../tutorial/presentation/app_help.dart';
import '../../tutorial/presentation/location_intro_screen.dart';
import '../../visit/data/recent_visits.dart';
import '../../visit/data/visit_providers.dart';
import '../../visit/data/visit_repository.dart';
import '../../visit/data/visit_sync_service.dart';
import '../../visit/data/visit_times_store.dart';
import '../../visit/presentation/arrival_dialog.dart';
import '../../weather/data/visit_habits_provider.dart';
import '../../weather/data/weather_providers.dart';

/// The selected main tab: 0 Home, 1 Explore, 2 Map, 3 Dashboard. Other
/// screens can switch it with `ref.read(shellTabProvider.notifier).select(i)`.
/// It starts at Home each time the main frame is opened.
final shellTabProvider = NotifierProvider.autoDispose<ShellTab, int>(
  ShellTab.new,
);

class ShellTab extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

class _CreateAction {
  const _CreateAction(
    this.id,
    this.icon,
    this.title,
    this.subtitle,
  );
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
}

/// The main app frame: 4 tabs + a central "+" button.
/// Tabs: Home, Explore, (+), Map, Dashboard.
///
/// It also starts the geofence watcher. When the user ENTERS a green space,
/// the check-in (before questions) opens automatically. If the app is
/// minimized at that moment, it opens when the user returns to the app.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WidgetsBindingObserver {
  int _index = 0;
  final Set<int> _visited = {0};

  // Targets for the EcoWell AI tour.
  final _exploreKey = GlobalKey();
  final _mapKey = GlobalKey();
  final _dashboardKey = GlobalKey();
  final _plusKey = GlobalKey();
  final _aiKey = GlobalKey();
  bool _guideOpen = false;

  StreamSubscription<GeofenceEvent>? _geoSub;
  StreamSubscription<NotificationTap>? _tapSub;
  StreamSubscription<NotificationGroup>? _alertSub;
  bool _appResumed = true;
  bool _visitOpen = false;
  GreenSpace? _pendingArrival;
  GreenSpace? _pendingExit;

  /// The offline notice is not permanent: it appears when the app opens
  /// without a connection, and each time the connection drops, then hides
  /// itself after [_offlineNoticeDuration] so it never covers the screens.
  bool _showOfflineNotice = false;
  Timer? _offlineNoticeTimer;
  static const _offlineNoticeDuration = Duration(seconds: 4);

  static const _pages = <Widget>[
    HomeScreen(),
    ExploreScreen(),
    MapScreen(),
    DashboardScreen(),
  ];

  // Choices shown when the "+" button is tapped. Quick Run is the hero
  // card on top of the sheet; these fill the grid below it.
  static const _actions = <_CreateAction>[
    _CreateAction(
      'breathing',
      Icons.air,
      'Breathing Exercise',
      'Slow your breathing with an animated guide',
    ),
    _CreateAction(
      'grounding',
      Icons.spa,
      'Grounding Exercise',
      'Come back to the present, step by step',
    ),
    _CreateAction(
      'share',
      Icons.photo_camera,
      'Share a Moment',
      'Post a photo to the community',
    ),
    _CreateAction(
      'stress',
      Icons.favorite_outline,
      'Check my stress',
      '4 quick questions, about 1 minute',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_startUp());
      _syncQueuedData(); // anything recorded offline last time
      _assistantNudges();
      unawaited(ref.read(reminderSchedulerProvider).reschedule());
      if (!ref.read(isOnlineProvider)) _showOfflineNoticeForAWhile();
      // Live hearts, comments and follows: a short alert at the top.
      _alertSub = ref
          .read(notificationsProvider.notifier)
          .incoming
          .listen(_showAlert);
    });
  }

  void _showAlert(NotificationGroup group) {
    if (!mounted) return;
    showNotificationAlert(
      context,
      group,
      onTap: () {
        if (mounted) unawaited(openNotification(context, ref, group));
      },
    );
  }

  @override
  void dispose() {
    _offlineNoticeTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _geoSub?.cancel();
    _tapSub?.cancel();
    _alertSub?.cancel();
    ref.read(geofenceServiceProvider).stop();
    super.dispose();
  }

  /// One screen at a time on start: the policy review (if the Terms
  /// changed), then location, then the EcoWell AI tour for new users.
  Future<void> _startUp() async {
    await _reviewConsentIfPolicyChanged();
    if (!mounted) return;
    final ready = await _initGeofence();
    if (ready && mounted) await _maybeStartTour();
  }

  // ---- policy updates --------------------------------------------------

  /// After the Terms and Privacy Policy change (kConsentVersion), shows the
  /// Privacy and Consent page once per app start, with the user's current
  /// choices filled in, until they agree to the new version.
  Future<void> _reviewConsentIfPolicyChanged() async {
    try {
      final profile = await ref.read(profileProvider.future);
      // New and Google users agree on the sign-up / complete-profile pages.
      if (profile['consented_at'] == null) return;
      final state = await ref.read(consentRepositoryProvider).load();
      if (state == null || !state.needsReview || !mounted) return;
      final choices = await ConsentScreen.open(
        context,
        updated: true,
        initial: ConsentChoices(community: state.community, ai: state.ai),
      );
      if (choices == null) return; // asked again next time
      await ref.read(consentRepositoryProvider).agree(choices);
      ref.invalidate(consentStateProvider);
    } catch (e) {
      logDebug('Consent review skipped: $e');
    }
  }

  // ---- offline notice ----------------------------------------------------

  /// Shows the offline strip for [_offlineNoticeDuration], then removes it.
  void _showOfflineNoticeForAWhile() {
    _offlineNoticeTimer?.cancel();
    if (!_showOfflineNotice) setState(() => _showOfflineNotice = true);
    _offlineNoticeTimer = Timer(_offlineNoticeDuration, _hideOfflineNotice);
  }

  void _hideOfflineNotice() {
    _offlineNoticeTimer?.cancel();
    _offlineNoticeTimer = null;
    if (_showOfflineNotice && mounted) {
      setState(() => _showOfflineNotice = false);
    }
  }

  // ---- geofence ----------------------------------------------------------

  /// Starts location watching. Returns false while the profile is not
  /// complete yet (the tour waits until it is).
  Future<bool> _initGeofence() async {
    try {
      // Only after the real profile is complete (birthdate + privacy
      // consent), not on the stand-in used when loading failed.
      final profile = await ref.read(profileProvider.future);
      if (!mounted) return false;
      if (!isProfileReady(profile)) return false;

      // "Not now" skips location for this app start; the screen shows
      // again next time.
      final allowed = await _showLocationIntroOnce();
      if (!mounted) return false;
      if (!allowed) return true;

      // Location first, right after "Continue" on the location screen.
      await LocationService.ensurePermission();
      if (!mounted) return false;

      // Then notifications: arrival alerts when the app is minimized.
      final notifications = NotificationService.instance;
      await notifications.init();
      _tapSub ??= notifications.taps.listen(_onNotificationTap);
      final launchTap = notifications.takeLaunchTap();
      if (launchTap != null) unawaited(_onNotificationTap(launchTap));
      await ref.read(recentVisitsProvider).load();
      await notifications.requestPermission();
      if (!mounted) return false;

      final service = ref.read(geofenceServiceProvider);
      _geoSub ??= service.events.listen(_onGeofenceEvent);

      // If a visit is still open, remember its place. Offline this must not
      // stop location watching from starting.
      try {
        final active = await ref
            .read(visitRepositoryProvider)
            .fetchActiveVisit();
        service.setActivePlace(active?.placeId);
      } catch (e) {
        logDebug('Open visit not loaded: $e');
      }

      final started = await service.start();
      if (started) ref.invalidate(weatherPositionProvider); // refresh weather
      if (!started && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location is off or not allowed. Turn it on so EcoWell can '
              'start your check-in when you arrive.',
            ),
          ),
        );
      }
      return true;
    } catch (e) {
      logDebug('Geofence init error: $e');
      return true;
    }
  }

  /// Explains location before the phone's permission popup. Returns
  /// whether to go ahead; once allowed, it is not shown again. Skipped
  /// when the phone already allows location.
  Future<bool> _showLocationIntroOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('location_rationale_seen') ?? false) return true;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        await prefs.setBool('location_rationale_seen', true);
        return true;
      }
    } catch (e) {
      logDebug('Location permission check failed: $e');
    }
    // Let Home show and its spoken greeting finish before this screen
    // covers it (the greeting waits for at most 8 seconds).
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await waitForHomeGreeting();
    if (!mounted) return false;
    final allow = await LocationIntroScreen.open(context);
    if (allow) await prefs.setBool('location_rationale_seen', true);
    return allow;
  }

  // ---- EcoWell AI tour and tips -------------------------------------------

  /// The EcoWell AI tour, once per account (and again from Settings).
  Future<void> _maybeStartTour() async {
    if (_guideOpen) return;
    if (await TutorialStorage.isDone(TutorialStorage.tour) || !mounted) {
      return;
    }
    _guideOpen = true;
    try {
      if (_index != 0) _select(0);
      final name = await _firstName();
      if (!mounted) return;
      final hi = name.isEmpty ? 'Hi!' : 'Hi $name!';
      final result = await AiGuide.show(
        context,
        questions: appHelpQuestions,
        steps: [
          GuideStep(
            kind: GuideKind.greeting,
            target: _aiKey,
            text:
                "$hi I'm **EcoWell AI**, your wellness companion. Want me to "
                'show you around? It only takes 20 seconds.',
          ),
          GuideStep(
            kind: GuideKind.stop,
            target: _exploreKey,
            text:
                '**Explore** is where people share their visits, runs and '
                'calm places.',
          ),
          GuideStep(
            kind: GuideKind.stop,
            target: _plusKey,
            text:
                'Feeling stressed right now? Tap **+** to check your stress, '
                'breathe, ground yourself or start a Quick Run.',
          ),
          GuideStep(
            kind: GuideKind.stop,
            target: _mapKey,
            text:
                'The **Map** shows green spaces near you and how '
                'quiet each one is.',
          ),
          GuideStep(
            kind: GuideKind.stop,
            target: _dashboardKey,
            text:
                'Your Stress Reduction Score and streak are in the '
                '**Dashboard**.',
          ),
          GuideStep(
            kind: GuideKind.ask,
            target: _aiKey,
            text:
                "That's it! I live in this bubble. Tap me anytime, or ask me "
                'something now:',
          ),
        ],
      );
      // Skipped or finished, it does not start again by itself.
      await TutorialStorage.markDone(TutorialStorage.tour);
      final question = result.question;
      if (question != null && mounted) {
        await openAppHelp(context, ref, question);
      }
    } finally {
      _guideOpen = false;
    }
  }

  Future<String> _firstName() async {
    try {
      final profile = await ref.read(profileProvider.future);
      final full = (profile['full_name'] as String?)?.trim() ?? '';
      return full.isEmpty ? '' : full.split(RegExp(r'\s+')).first;
    } catch (_) {
      return '';
    }
  }

  /// The first time the Map tab opens: how to use it.
  Future<void> _maybeShowMapTip() async {
    if (_guideOpen) return;
    if (await TutorialStorage.isDone(TutorialStorage.mapTip)) return;
    // Give the map a moment to appear first.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    // Left the Map tab (or the tour opened) meanwhile: the tip waits for
    // the next visit instead of being marked seen without showing.
    if (!mounted || _index != 2 || _guideOpen) return;
    _guideOpen = true;
    try {
      await TutorialStorage.markDone(TutorialStorage.mapTip);
      if (!mounted) return;
      await AiGuide.tip(
        context,
        text:
            'Each pin is a green space. Tap one to see its **Quiet Score**, '
            'photos and reviews.',
      );
    } finally {
      _guideOpen = false;
    }
  }

  /// "Show app tour again" in Settings.
  Future<void> _replayTour() async {
    // Wait for Settings to close first.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (mounted) await _maybeStartTour();
  }

  void _onGeofenceEvent(GeofenceEvent e) {
    // Always saved, even while a visit screen is open or the app is in the
    // background: shown as the visit's arrival and departure.
    final times = ref.read(visitTimesStoreProvider);
    final placeId = e.space.id;
    switch (e.type) {
      case GeofenceEventType.entered:
        unawaited(times.recordArrival(placeId, e.time));
      case GeofenceEventType.exited:
        unawaited(times.recordDeparture(placeId, e.time));
        // Also the departure of a visit here that was already finished.
        final sync = ref.read(visitSyncServiceProvider);
        unawaited(
          times
              .recordLeftAfterVisit(placeId, e.time)
              .then((_) => sync.sendPlaceTimes())
              .catchError((Object err) => logDebug('Visit departure: $err')),
        );
      case GeofenceEventType.returned:
        // Back inside: nothing to ask, the visit just goes on.
        unawaited(times.clearDeparture(placeId));
        if (_pendingExit?.id == placeId) _pendingExit = null;
        return;
    }

    if (ref
        .read(geofenceServiceProvider)
        .isManualNavigationTarget(e.space.id)) {
      return;
    }
    if (e.type == GeofenceEventType.entered) {
      unawaited(_onArrival(e.space));
    } else {
      if (_appResumed) {
        _askToFinish(e.space);
      } else {
        _pendingExit = e.space;
        NotificationService.instance.showExit(e.space);
      }
    }
  }

  /// Arrived at a place. EcoWell open: chime, buzz and the arrival pop-up
  /// ("Check in" / "Maybe later"). In the background or with the screen
  /// locked: the arrival notification (CHECK IN / LATER), and the pop-up
  /// when the user comes back to EcoWell.
  ///
  /// Nothing when a visit screen is already open, or when a visit here was
  /// just finished or cancelled, or the user said "Later": then the
  /// "arrival" is most likely GPS drift while they stand in the place.
  Future<void> _onArrival(GreenSpace space) async {
    final service = ref.read(geofenceServiceProvider);
    final quiet = await ref.read(recentVisitsProvider).quietAt(space.id);
    if (!mounted) return;
    if (quiet || visitScreensOpen.value > 0) {
      // The geofence marked this place as having an open visit; there is
      // none, so it must not later ask "Leaving ...?" about it.
      if (visitScreensOpen.value == 0) service.onVisitClosed();
      logDebug('Arrival at ${space.name} ignored (visit just closed or open)');
      return;
    }
    if (_appResumed) {
      unawaited(ArrivalAlert.play());
      await _askToCheckIn(space);
    } else {
      _pendingArrival = space; // the pop-up shows when the user comes back
      unawaited(NotificationService.instance.showArrival(space));
    }
  }

  /// The arrival pop-up. Check in opens the 4 questions. Maybe later only
  /// closes it: no visit starts, Home shows "You're here · Check in" while
  /// the user is inside, and the pop-up stays away for a while.
  Future<void> _askToCheckIn(GreenSpace space) async {
    if (!mounted ||
        _arrivalDialogOpen ||
        _visitOpen ||
        visitScreensOpen.value > 0) {
      return;
    }
    _arrivalDialogOpen = true;
    var checkIn = false;
    try {
      checkIn = await showArrivalDialog(context, space);
    } finally {
      _arrivalDialogOpen = false;
    }
    if (!mounted) return;
    unawaited(NotificationService.instance.cancelFor(space.id));
    if (checkIn) {
      _openVisit(space);
    } else {
      await _checkInLater(space);
    }
  }

  /// "Maybe later" / "LATER": no visit, no "Leaving ...?" question later.
  Future<void> _checkInLater(GreenSpace space) async {
    await ref.read(recentVisitsProvider).markLater(space.id);
    if (!mounted) return;
    ref.read(geofenceServiceProvider).onVisitClosed();
  }

  /// The arrival pop-up is showing (never two at once).
  bool _arrivalDialogOpen = false;

  /// Whether the user has a started visit at [placeId] (on the phone or the
  /// server). A visit whose arrival questions were never answered is closed
  /// instead: asking to "finish" it would open those questions after the
  /// user already left. False when it cannot be checked.
  Future<bool> _hasOpenVisitAt(String placeId) async {
    final repo = ref.read(visitRepositoryProvider);
    try {
      final active = await repo.fetchActiveVisit();
      if (active == null || active.placeId != placeId) return false;
      if (!active.answeredArrival) {
        await repo.abandonVisit(active.visitId);
        if (mounted) ref.invalidate(activeVisitProvider);
        return false;
      }
      return true;
    } catch (e) {
      logDebug('Open visit check failed: $e');
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (!_appResumed) return;

    _syncQueuedData();
    _assistantNudges();
    ref.invalidate(locationAccessProvider);
    ref.invalidate(userPositionProvider);

    final arrival = _pendingArrival;
    final exit = _pendingExit;
    _pendingArrival = null;
    _pendingExit = null;
    if (arrival != null) {
      unawaited(_showPendingArrival(arrival));
    } else if (exit != null) {
      _askToFinish(exit);
    }
  }

  /// Back in EcoWell after an arrival in the background: the arrival
  /// pop-up, unless the user already answered the notification (CHECK IN
  /// opens the questions, LATER is saved on the phone).
  Future<void> _showPendingArrival(GreenSpace space) async {
    // A tap on the notification arrives just after the app resumes; give
    // it the chance to go first.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted || !_appResumed) return;
    if (await ref.read(recentVisitsProvider).quietAt(space.id)) return;
    if (!mounted) return;
    await _askToCheckIn(space);
  }

  /// Location watching could not start (no places loaded yet, e.g. the very
  /// first start without a connection): tries again once back online.
  Future<void> _restartGeofenceIfStopped() async {
    final service = ref.read(geofenceServiceProvider);
    // _geoSub is set once the user allowed location for this app start.
    if (_geoSub == null || service.isRunning) return;
    final started = await service.start();
    if (started) logDebug('Geofence started after reconnecting');
  }

  /// The assistant may write first: this morning's or afternoon's
  /// suggestion, and a stress check message that waited for the
  /// connection. Its message pops out of the assistant bubble.
  void _assistantNudges() {
    final nudges = ref.read(aiNudgesProvider);
    unawaited(nudges.retryPending());
    unawaited(nudges.maybeSuggest());
  }

  /// Uploads visits, runs and reviews that were recorded offline. Runs when
  /// the connection comes back and whenever the app is opened again.
  /// Reviews go last: the database only takes them once the visit is there.
  Future<void> _syncQueuedData() async {
    final syncedVisits = await ref.read(visitSyncServiceProvider).syncAll();
    final syncedRuns = await ref.read(runSyncServiceProvider).syncAll();
    final syncedReviews = await ref
        .read(reviewRepositoryProvider)
        .flushPending()
        .catchError((Object e) {
          logDebug('Review sync failed: $e');
          return false;
        });
    final syncedChecks = await ref
        .read(stressRepositoryProvider)
        .flushPending();
    if (syncedChecks && mounted) ref.invalidate(stressChecksProvider);
    if ((!syncedVisits && !syncedRuns && !syncedReviews) || !mounted) return;
    ref.invalidate(profileProvider); // streak may have changed
    ref.invalidate(dashboardProvider);
    ref.invalidate(visitHabitsProvider); // best time outside
    ref.invalidate(activeVisitProvider);
    // Plan the reminders again from the visits that were just uploaded.
    if (syncedVisits) {
      unawaited(ref.read(reminderSchedulerProvider).reschedule());
    }
    ref.invalidate(greenSpacesProvider); // review stars and counts too
    ref.invalidate(runHistoryProvider);
  }

  /// Opens the visit flow (before questions, or where the visit left off).
  /// Never on top of a visit screen that is already open (one opened from
  /// Home, a place's page or directions counts too).
  void _openVisit(GreenSpace space) {
    if (!mounted || _visitOpen || visitScreensOpen.value > 0) return;
    _visitOpen = true;
    // Only this place's alert: cancelAll also removed the scheduled
    // reminders (visit, streak, stress check).
    unawaited(NotificationService.instance.cancelFor(space.id));
    context.push<void>('/visit', extra: space).whenComplete(() {
      _visitOpen = false;
      ref.invalidate(activeVisitProvider);
    });
  }

  /// The user tapped an EcoWell notification ("arrival:id" / "exit:id"),
  /// or one of its buttons.
  Future<void> _onNotificationTap(NotificationTap tap) async {
    final parts = tap.payload.split(':');
    if (parts.length != 2) return;
    final kind = parts[0];
    final placeId = parts[1];
    try {
      // An old "You left" notification for a visit that is already finished
      // must not start a new visit with the arrival questions.
      if (kind == 'exit' && !await _hasOpenVisitAt(placeId)) return;
      if (kind != 'arrival' && kind != 'exit') return;
      final spaces = await ref.read(greenSpacesProvider.future);
      final match = spaces.where((s) => s.id == placeId);
      if (match.isEmpty || !mounted) return;
      final space = match.first;
      if (kind == 'exit') {
        _pendingExit = null;
        _openVisit(space);
        return;
      }
      // Arrival: answered here, so the pop-up after resuming is not needed.
      if (_pendingArrival?.id == placeId) _pendingArrival = null;
      switch (tap.action) {
        case arrivalCheckInAction:
          // Close the pop-up if it is already showing, then the questions.
          if (_arrivalDialogOpen) {
            Navigator.of(context, rootNavigator: true).pop(true);
          }
          if (!_arrivalDialogOpen) _openVisit(space);
        case arrivalLaterAction:
          await _checkInLater(space); // normally saved in the background
        default:
          // The notification itself: the pop-up, so the user chooses.
          await _askToCheckIn(space);
      }
    } catch (e) {
      logDebug('Notification tap error: $e');
    }
  }

  Future<void> _askToFinish(GreenSpace space) async {
    if (!mounted || _visitOpen || visitScreensOpen.value > 0) return;
    // Only for a visit that is still open here. Otherwise "Finish visit"
    // would start a NEW visit and ask the arrival questions again.
    if (!await _hasOpenVisitAt(space.id)) {
      ref.read(geofenceServiceProvider).onVisitClosed();
      return;
    }
    if (!mounted || visitScreensOpen.value > 0) return;
    final finish = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Leaving ${space.name}?'),
        content: const Text(
          'It looks like you have left. Finish your visit and tell us how '
          'you feel now?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Finish visit'),
          ),
        ],
      ),
    );
    if (finish == true) _openVisit(space);
  }

  // ---- navigation bar ------------------------------------------------------

  /// Another screen asked for a different tab.
  void _onTabRequested(int i) {
    if (!mounted || i == _index) return;
    setState(() {
      _index = i;
      _visited.add(i);
    });
    if (i == 2) unawaited(_maybeShowMapTip());
  }

  void _select(int i) {
    setState(() {
      _index = i;
      _visited.add(i);
    });
    ref.read(shellTabProvider.notifier).select(i);
    if (i == 2) unawaited(_maybeShowMapTip());
  }

  void _comingSoon(String name) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$name is coming soon.')));
  }

  /// Handles a tap on one of the "+" choices.
  void _onAction(_CreateAction a) {
    switch (a.id) {
      case 'breathing':
        context.push('/activities/breathing');
        break;
      case 'grounding':
        context.push('/activities/grounding');
        break;
      case 'stress':
        context.push('/stress-check');
        break;
      default:
        _comingSoon(a.title);
    }
  }

  void _showCreateSheet() {
    showEcoSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Start an activity',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _QuickRunCard(
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.push('/run');
                },
              ),
              const SizedBox(height: 12),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.0,
                children: [
                  for (final a in _actions)
                    _ActionCard(
                      action: a,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _onAction(a);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(shellTabProvider, (_, i) => _onTabRequested(i));
    ref.listen<int>(tourRequestProvider, (_, _) => unawaited(_replayTour()));

    // Back online: send whatever the user did without a connection.
    // Losing the connection later only earns a short notice, no permanent bar.
    ref.listen<bool>(isOnlineProvider, (previous, next) {
      if (next) {
        _hideOfflineNotice();
        _syncQueuedData();
        _assistantNudges();
        unawaited(_restartGeofenceIfStopped());
      } else {
        _showOfflineNoticeForAWhile();
      }
    });

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            children: [
              Column(
                children: [
                  if (_showOfflineNotice) const OfflineStrip(),
                  Expanded(
                    child: IndexedStack(
                      index: _index,
                      children: [
                        for (var i = 0; i < _pages.length; i++)
                          _visited.contains(i)
                              ? _pages[i]
                              : const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ],
              ),
              // The key goes on the bubble itself: AiChatHead fills the
              // whole frame, so a key around it measured the full screen and
              // pushed the tour's first card off the bottom of the screen.
              AiChatHead(
                area: Size(constraints.maxWidth, constraints.maxHeight),
                bubbleKey: _aiKey,
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        key: _plusKey,
        onPressed: _showCreateSheet,
        shape: const CircleBorder(),
        tooltip: 'Start an activity',
        child: const Icon(Icons.add, size: 32),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        padding: EdgeInsets.zero,
        height: 64,
        child: Row(
          children: [
            _NavItem(
              icon: Icons.home_outlined,
              selectedIcon: Icons.home,
              label: 'Home',
              selected: _index == 0,
              onTap: () => _select(0),
            ),
            _NavItem(
              key: _exploreKey,
              icon: Icons.explore_outlined,
              selectedIcon: Icons.explore,
              label: 'Explore',
              selected: _index == 1,
              onTap: () => _select(1),
            ),
            const Expanded(child: SizedBox()), // space under the + button
            _NavItem(
              key: _mapKey,
              icon: Icons.map_outlined,
              selectedIcon: Icons.map,
              label: 'Map',
              selected: _index == 2,
              onTap: () => _select(2),
            ),
            _NavItem(
              key: _dashboardKey,
              icon: Icons.insights_outlined,
              selectedIcon: Icons.insights,
              label: 'Dashboard',
              selected: _index == 3,
              onTap: () => _select(3),
            ),
          ],
        ),
      ),
    );
  }
}

/// The big "Quick Run" card at the top of the "+" sheet.
class _QuickRunCard extends StatelessWidget {
  const _QuickRunCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: AppColors.primaryButtonGradient,
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.directions_run,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Run',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Record your walk or run on the map. '
                        'Works offline too.',
                        style: TextStyle(
                          color: AppColors.textOnDarkMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One card of the grid under the Quick Run hero card.
class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.action, required this.onTap});

  final _CreateAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Icon(action.icon, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action.title,
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      action.subtitle,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? selectedIcon : icon, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}