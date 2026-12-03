import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/audio/audio_assets.dart';
import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/theme/status_bar.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/ecowell_logo.dart';
import '../../activities/presentation/activity_support.dart';
import '../../announcements/presentation/announcement_bell.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../../community/presentation/share_sheet.dart';
import '../../community/presentation/suggested_users_section.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../map/domain/place_search.dart';
import '../../reviews/domain/place_review.dart';
import '../../stress/presentation/stress_reminder_card.dart';
import '../../visit/data/visit_providers.dart';
import '../../visit/domain/visit_models.dart';
import '../../visit/presentation/streak_popup.dart'; // adjust if it lives elsewhere
import '../../weather/presentation/weather_card.dart';
import '../data/greeting_welcome_storage.dart';
import '../data/home_greeting_status.dart';
import '../data/name_clip.dart';
import '../data/profile_providers.dart';
import 'active_visit_card.dart';
import 'hero_banner.dart';
import 'home_search_bar.dart';
import 'streak_status.dart';

part 'home_header.dart';
part 'home_places.dart';

/// Turn the spoken greeting on or off for the whole Home screen.
const bool _kAutoGreeting = true;

/// How long the app must stay in the background before the greeting plays
/// again on return. This avoids repeating it when someone only switches apps
/// for a moment.
const Duration _kGreetAfterAway = Duration(seconds: 5);

/// Home tab: profile, streak, and a card for a visit in progress.
/// If the profile has no birthdate or no consent yet (Google sign-in, old
/// test accounts), it sends the user to the Complete Profile screen first.
/// Keep this check when the real Home content is built.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  // Static, so it survives this screen being rebuilt when the user navigates
  // away and back inside the app. It resets only when the app process restarts.
  static bool _greetedThisLaunch = false;

  /// The real profile is loaded and complete (see [isProfileReady]).
  bool _profileReady = false;

  /// Waits for Home to show again before greeting (see [_speakGreeting]).
  Timer? _greetRetry;
  // Which broken streak we already checked this session, so the saved flag
  // is not re-read on every rebuild. Identified by the last visit's time.
  int? _lostCheckedMarker;
  SharedPreferences? _prefs;
  String _userId = '';

  DateTime? _pausedAt;
  Timer? _ticker;
  String _latestName = '';
  DateTime? _latestCreatedAt;

  Timer? _searchDebounce;
  String _query = '';
  String _debouncedQuery = '';
  int _searchRevision = 0;
  bool _searchLoading = false;

  final GlobalKey _headerKey = GlobalKey();
  double? _headerHeight;
  late final ScrollController _scrollController;
  final VoiceGuide _voice = VoiceGuide();

  /// "userId|name" once the name clip exists on the phone.
  String _ensuredKey = '';

  /// Name-clip creation in progress, failed attempts this launch, and when
  /// the next attempt may start (each ElevenLabs call costs credits).
  bool _ensuring = false;
  int _ensureFailures = 0;
  DateTime? _ensureRetryAt;
  Timer? _ensureRetryTimer;
  static const _maxEnsureFailures = 3;

  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance()
        .then((p) {
          if (mounted) setState(() => _prefs = p);
        })
        .catchError((Object e) {
          logDebug('Could not open saved settings: $e');
        });
    // Re-check the 24-hour window every minute so the countdown stays right
    // and a streak that runs out while the app is open is noticed.
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    homeSearchQuery.addListener(_onSearchChanged);
    _query = homeSearchQuery.value;
    _debouncedQuery = _query.trim();
    _scrollController = ScrollController()
      ..addListener(() => _scrollOffset.value = _scrollController.offset);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _voice.dispose();
    _searchDebounce?.cancel();
    _ensureRetryTimer?.cancel();
    _greetRetry?.cancel();
    homeSearchQuery.removeListener(_onSearchChanged);
    _scrollController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  /// On return: refresh the streak data (a new day may have started while
  /// the app was in the background) and replay the greeting after a real break.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _pausedAt;
      _pausedAt = null;
      ref.invalidate(profileProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) setState(() {});
      if (_kAutoGreeting &&
          left != null &&
          DateTime.now().difference(left) >= _kGreetAfterAway) {
        _speakGreeting();
      }
    }
  }

  static String _dayPeriod() {
    final h = DateTime.now().hour;
    return h < 12 ? 'morning' : (h < 18 ? 'afternoon' : 'evening');
  }

  /// Creates the spoken-name clip in the background. The key is remembered
  /// only after success; a failure retries after 30 s, then 2 min, up to
  /// [_maxEnsureFailures] times per launch.
  Future<void> _ensureNameClip(String uid, String name, String key) async {
    if (!mounted) {
      _ensuring = false;
      return;
    }
    final clips = ref.read(nameClipProvider);
    unawaited(clips.cleanupLegacy(uid));
    final ok = await clips.ensure(uid, name);
    _ensuring = false;
    if (!mounted) return;
    if (ok) {
      _ensuredKey = key;
      _ensureFailures = 0;
      _ensureRetryAt = null;
      return;
    }
    _ensureFailures++;
    if (_ensureFailures >= _maxEnsureFailures) {
      logDebug(
        'Name clip: giving up for this launch after '
        '$_ensureFailures failed attempts',
      );
      return;
    }
    final delay = _ensureFailures == 1
        ? const Duration(seconds: 30)
        : const Duration(minutes: 2);
    _ensureRetryAt = DateTime.now().add(delay);
    _ensureRetryTimer?.cancel();
    // Rebuild after the delay so the check in build() runs again.
    _ensureRetryTimer = Timer(delay + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  /// Prepares the greeting (the name clip may take a few seconds), then
  /// plays it only while Home is showing. If another screen covers Home by
  /// then, it waits and plays when Home is back, and the one-time "Welcome"
  /// clip is only used when it is actually heard.
  Future<void> _speakGreeting() async {
    final name = _latestName.trim();
    if (name.isEmpty || !_profileReady || !mounted) return;
    if (homeGreetingBusy.value) return;
    homeGreetingBusy.value = true;
    try {
      final uid = _userId;
      final clips = ref.read(nameClipProvider);

      String? namePath;
      if (uid.isNotEmpty) {
        namePath = await clips.cachedPath(uid, name);
        if (namePath == null && ref.read(isOnlineProvider)) {
          try {
            await clips.ensure(uid, name).timeout(const Duration(seconds: 5));
            namePath = await clips.cachedPath(uid, name);
          } catch (e) {
            // The greeting plays without the name; the next greeting retries.
            logDebug('Name clip not ready for the greeting: $e');
          }
        }
      }
      if (!mounted) return;
      if (!_homeShowing()) {
        _greetWhenHomeShows();
        return;
      }

      await GreetingWelcomeStorage.seedFromAccount(uid, _latestCreatedAt);
      final isFirstGreeting = await GreetingWelcomeStorage.shouldPlayWelcome(
        uid,
      );
      if (!mounted) return;
      await _voice.playSequence([
        VoiceClip.asset(AudioAssets.greetingFor(_dayPeriod())),
        if (namePath != null) VoiceClip.file(namePath),
        VoiceClip.asset(isFirstGreeting
            ? AudioAssets.welcome
            : AudioAssets.welcomeBack),
      ]);
    } finally {
      homeGreetingBusy.value = false;
    }
  }

  /// True when no other screen or pop-up covers Home.
  bool _homeShowing() => ModalRoute.of(context)?.isCurrent ?? true;

  /// Checks every second (for up to 2 minutes) until Home shows again, then
  /// plays the greeting.
  void _greetWhenHomeShows() {
    _greetRetry?.cancel();
    var tries = 0;
    _greetRetry = Timer.periodic(const Duration(seconds: 1), (timer) {
      tries++;
      if (!mounted || tries > 120) {
        timer.cancel();
        return;
      }
      if (_homeShowing()) {
        timer.cancel();
        unawaited(_speakGreeting());
      }
    });
  }

  /// A live streak opens the celebration pop-up. An ended or empty streak
  /// opens the matching "streak ended" pop-up: same layout, but calmer (the
  /// flame goes out, no confetti).
  Future<void> _openStreak({
    required int streak,
    required StreakStatus status,
    required int longest,
    required DateTime? lastVisit,
  }) async {
    final shown = shownStreak(status, streak);
    if (status == StreakStatus.lost) {
      await showStreakLostPopup(
        context,
        ended: true,
        lostStreak: streak,
        longest: longest,
        lastVisit: lastVisit,
      );
      // After the user has seen it, the streak row resets to "Start your streak".
      if (lastVisit != null) await _acknowledgeLost(lastVisit);
      return;
    }
    if (status == StreakStatus.none || shown <= 0) {
      // No streak yet: a bright invitation, not the grey "ended" screen.
      await showStreakStartPopup(context);
      return;
    }
    final left = streakTimeLeft(lastVisit);
    await showStreakPopup(
      context,
      shown,
      visitedToday: status == StreakStatus.doneToday,
      timeLeft: left == null ? null : formatTimeLeft(left),
    );
  }

  /// Opens the "streak ended" pop-up the first time this broken streak is
  /// seen. It is marked as seen when the user closes it (see
  /// [_acknowledgeLost]), and Home then goes back to "Start your streak".
  Future<void> _maybeShowLost({
    required String userId,
    required int marker,
    required int streak,
    required int longest,
    required DateTime lastVisit,
  }) async {
    final prefs = _prefs;
    if (prefs == null || !mounted) return;
    if (prefs.getInt('streak_lost_seen_$userId') == marker) return;
    // Only pop up over Home itself, never over another screen. Try again on
    // the next rebuild if Home is not the current screen right now.
    if (ModalRoute.of(context)?.isCurrent != true) {
      _lostCheckedMarker = null;
      return;
    }
    await _openStreak(
      streak: streak,
      status: StreakStatus.lost,
      longest: longest,
      lastVisit: lastVisit,
    );
  }

  /// Remembers, per user, that this broken streak has been seen.
  Future<void> _acknowledgeLost(DateTime lastVisit) async {
    final prefs = _prefs;
    if (prefs == null || _userId.isEmpty) return;
    try {
      await prefs.setInt(
        'streak_lost_seen_$_userId',
        lastVisit.millisecondsSinceEpoch,
      );
    } catch (e) {
      logDebug('Could not save the broken streak flag: $e');
    }
    if (mounted) setState(() {});
  }

  void _measureHeader() {
    if (!mounted) return;
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final height = box.size.height;
    if (_headerHeight == null || (height - _headerHeight!).abs() > 0.5) {
      setState(() => _headerHeight = height);
    }
  }

  void _onSearchChanged() {
    final query = homeSearchQuery.value;
    if (query == _query) return;

    _searchDebounce?.cancel();
    final revision = ++_searchRevision;
    setState(() {
      _query = query;
      _searchLoading = query.trim().isNotEmpty;
    });

    if (query.trim().isEmpty) {
      setState(() {
        _debouncedQuery = '';
        _searchLoading = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || revision != _searchRevision) return;
      setState(() {
        _debouncedQuery = query.trim();
        _searchLoading = false;
      });
    });
  }

  // --- function: unchanged ---
  Future<void> _resume(
    BuildContext context,
    WidgetRef ref,
    ActiveVisitInfo visit,
  ) async {
    final spaces = await ref.read(greenSpacesProvider.future);
    final match = spaces.where((s) => s.id == visit.placeId);
    if (match.isEmpty || !context.mounted) return;
    await context.push<void>('/visit', extra: match.first);
    ref.invalidate(activeVisitProvider);
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final online = ref.watch(isOnlineProvider); // NEW
    // --- function: unchanged ---
    ref.listen<AsyncValue<Map<String, dynamic>>>(profileProvider, (_, next) {
      next.whenData((p) {
        // Not for the stand-in profile used when loading failed: it has no
        // birthdate or consent even for a finished account.
        if (needsCompleteProfile(p)) {
          context.go('/complete-profile', extra: p['birthdate'] == null);
        }
      });
    });

    final profile = ref.watch(profileProvider);
    final activeAsync = ref.watch(activeVisitProvider);
    final active = activeAsync.hasValue ? activeAsync.value : null;

    // The layout always shows. Data that is missing (loading or offline)
    // only hides or replaces the parts that need it.
    final p = profile.hasValue ? profile.value : null;
    final name = p == null ? '' : '${p['full_name']}';
    final userId = p?['id'] as String? ?? '';
    final avatarUrl = (p?['avatar_url'] as String?)?.trim() ?? '';
    final rawCreatedAt = p?['created_at'];
    DateTime? createdAt;
    if (rawCreatedAt is String) {
      createdAt = DateTime.tryParse(rawCreatedAt)?.toLocal();
    }
    final streak = p?['streak_count'];
    final streakNum = streak is num ? streak.toInt() : 0;
    final profileFailed = profile.hasError && !profile.hasValue;

    // Streak status comes from the last visit date, so a missed day shows up
    // even if the stored streak number has not been reset yet.
    final dash = ref.watch(dashboardProvider);
    final dashData = dash.hasValue ? dash.value : null;
    DateTime? lastVisit;
    if (dashData != null && dashData.recent.isNotEmpty) {
      lastVisit = dashData.recent
          .map((v) => v.entryTime)
          .reduce((a, b) => a.isAfter(b) ? a : b);
    }
    // The dashboard count is the live one. The number saved on the profile can
    // be stale, so it is only a fallback while the dashboard has not loaded.
    final serverStreak = dashData?.streakCount ?? streakNum;
    final rawStatus = p == null
        ? StreakStatus.unknown
        : streakStatusFor(
            streak: serverStreak,
            longest: dashData?.longestStreak ?? 0,
            lastVisit: lastVisit,
          );
    // Once the user has seen the "streak ended" pop-up for this broken streak,
    // Home goes back to "Start your streak". Until the saved flag is loaded we
    // assume it was seen, so a returning user never sees a flash of "ended".
    _userId = userId;
    var streakStatus = rawStatus;
    if (rawStatus == StreakStatus.lost) {
      final prefs = _prefs;
      final seen = prefs == null || userId.isEmpty || lastVisit == null
          ? true
          : prefs.getInt('streak_lost_seen_$userId') ==
                lastVisit.millisecondsSinceEpoch;
      if (seen) streakStatus = StreakStatus.none;
    }
    final longest = dashData?.longestStreak ?? 0;
    final leftDuration = streakTimeLeft(lastVisit);
    final leftText = leftDuration == null ? null : formatTimeLeft(leftDuration);
    // Tell the user about a broken streak once. The streak is identified by
    // the time of the last visit, so a later, different break is told again.
    if (streakStatus == StreakStatus.lost &&
        lastVisit != null &&
        userId.isNotEmpty &&
        _lostCheckedMarker != lastVisit.millisecondsSinceEpoch) {
      final marker = lastVisit.millisecondsSinceEpoch;
      _lostCheckedMarker = marker;
      final visit = lastVisit;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _maybeShowLost(
          userId: userId,
          marker: marker,
          streak: serverStreak,
          longest: longest,
          lastVisit: visit,
        ),
      );
    }

    // First open of the app: greet once the real, complete profile has
    // loaded. Not before Complete Profile, and not on the stand-in profile,
    // so a new user's one-time "Welcome" clip is not used up too early.
    _latestName = name;
    _latestCreatedAt = createdAt;
    _profileReady = p != null && isProfileReady(p);
    if (_kAutoGreeting &&
        _profileReady &&
        !_greetedThisLaunch &&
        name.trim().isNotEmpty) {
      _greetedThisLaunch = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _speakGreeting());
    }

    final ensureKey = '$userId|${name.trim()}';
    final retryAt = _ensureRetryAt;
    if (online &&
        userId.isNotEmpty &&
        name.trim().isNotEmpty &&
        _ensuredKey != ensureKey &&
        !_ensuring &&
        _ensureFailures < _maxEnsureFailures &&
        (retryAt == null || DateTime.now().isAfter(retryAt))) {
      _ensuring = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureNameClip(userId, name, ensureKey),
      );
    }

    // Banner size, used to decide how much green sits behind it.
    final pad = Responsive.horizontalPadding(context) + 2;
    final bannerH = HeroBanner.heightFor(context);
    final searching = _query.trim().isNotEmpty;

    void retry() {
      ref.invalidate(profileProvider);
      ref.invalidate(greenSpacesProvider);
      ref.invalidate(activeVisitProvider);
    }

    Future<void> refresh() async {
      retry();
      try {
        await ref.read(greenSpacesProvider.future);
      } catch (_) {
        // Errors are shown by the sections themselves.
      }
    }

    // The real header height is measured after layout so the scroll area and
    // the green background line up with the fixed bar on every screen size.
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureHeader());
    final headerHeight = _headerHeight ?? _estimateHeaderHeight(context);
    final extraGreen = searching ? 0.0 : bannerH * 0.45;

    return StatusBarStyle(
      darkBackground: true,
      child: Scaffold(
        backgroundColor: context.eco.background,
        resizeToAvoidBottomInset: false,
        body: PopScope(
          canPop: _query.trim().isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _query.trim().isNotEmpty) {
              homeSearchQuery.value = '';
              FocusManager.instance.primaryFocus?.unfocus();
            }
          },
          child: Stack(
            children: [
              // Green header background. It retracts toward the search bar as
              // the user scrolls and grows back when they return to the top.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _scrollOffset,
                  builder: (context, offset, _) {
                    final collapse = extraGreen <= 0
                        ? 0.0
                        : (offset / extraGreen).clamp(0.0, 1.0);
                    return Container(
                      height: headerHeight + extraGreen * (1 - collapse),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF1B4D36), Color(0xFF143D2B)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(28),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Content starts right below the fixed header, so it slides under
              // the bar instead of painting over it.
              Positioned(
                top: headerHeight,
                left: 0,
                right: 0,
                bottom: 0,
                child: RefreshIndicator(
                  color: AppColors.primaryGreen,
                  onRefresh: refresh,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!searching)
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: pad),
                            child: const HeroBanner(),
                          ),
                        if (searching)
                          _searchLoading
                              ? Padding(
                                  padding: _pad(context).copyWith(top: 16),
                                  child: const _PlaceSkeleton(),
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: _PlacesSection(
                                    searchQuery: _debouncedQuery,
                                    searchResults: true,
                                  ),
                                )
                        else ...[
                          SizedBox(height: Responsive.size(context, 16)),
                          if (profileFailed) ...[
                            Padding(
                              padding: _pad(context),
                              child: _OfflineBanner(onRetry: retry),
                            ),
                            SizedBox(height: Responsive.size(context, 16)),
                          ],
                          // A visit in progress is the most urgent thing on
                          // Home, so it comes before the streak.
                          if (active != null) ...[
                            Padding(
                              padding: _pad(context),
                              child: ActiveVisitCard(
                                placeName: active.placeName,
                                onTap: () => _resume(context, ref, active),
                              ),
                            ),
                            SizedBox(height: Responsive.size(context, 12)),
                          ],
                          // Streak row. Tap it for the streak pop-up.
                          if (p != null)
                            Padding(
                              padding: _pad(context),
                              child: _StreakRow(
                                streak: shownStreak(streakStatus, serverStreak),
                                status: streakStatus,
                                timeLeft: leftText,
                                onTap: () => _openStreak(
                                  streak: serverStreak,
                                  status: streakStatus,
                                  longest: longest,
                                  lastVisit: lastVisit,
                                ),
                              ),
                            )
                          else if (!profileFailed)
                            Padding(
                              padding: _pad(context),
                              child: _LoadingBar(
                                height: Responsive.size(context, 56),
                              ),
                            ),
                          SizedBox(height: Responsive.size(context, 12)),
                          StressReminderCard(
                            ready: dashData != null,
                            lastVisit: lastVisit,
                            padding: _pad(context),
                          ),
                          Padding(
                            padding: _pad(context),
                            child: const WeatherCard(),
                          ),
                          SizedBox(height: Responsive.size(context, 24)),
                          Padding(
                            padding: _pad(context),
                            child: const SuggestedUsersSection(
                              title: 'Who to Follow',
                            ),
                          ),
                          SizedBox(height: Responsive.size(context, 24)),
                          const _SectionHeader(
                            title: 'Calm places for you',
                            subtitle:
                                'Ranked by wellness score. Explore nearby spots '
                                'to relax, stay active, and recharge.',
                          ),
                          SizedBox(height: Responsive.size(context, 14)),
                          const _PlacesSection(),
                          // Room for the bottom bar and the + button.
                          SizedBox(height: Responsive.size(context, 96)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Fixed top bar + greeting + search bar.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _Header(
                  key: _headerKey,
                  name: name,
                  avatarUrl: avatarUrl,
                  onSpeak: _speakGreeting,
                  onProfile: userId.isEmpty
                      ? null
                      : () => context.push('/u/$userId'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static double _estimateHeaderHeight(BuildContext context) {
    return MediaQuery.paddingOf(context).top +
        Responsive.size(context, 10) +
        Responsive.size(context, 38) +
        Responsive.size(context, 10) +
        Responsive.size(context, 20) +
        Responsive.size(context, 12) +
        Responsive.size(context, 40) +
        Responsive.size(context, 14);
  }

  static EdgeInsets _pad(BuildContext context) => EdgeInsets.symmetric(
    horizontal: Responsive.horizontalPadding(context) + 2,
  );
}

// ─────────────────────────── Header ───────────────────────────
