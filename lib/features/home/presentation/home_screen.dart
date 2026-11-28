import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/ecowell_logo.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../../community/presentation/place_comments_sheet.dart';
import '../../community/presentation/share_sheet.dart';
import '../../community/presentation/suggested_users_section.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../visit/data/visit_providers.dart';
import '../../visit/domain/visit_models.dart';
import '../../announcements/presentation/announcement_bell.dart';
import '../../dashboard/data/dashboard_repository.dart';
import 'streak_status.dart';
import '../data/profile_providers.dart';
import '../../../core/audio/audio_assets.dart';
import '../../activities/presentation/activity_support.dart';
import '../data/greeting_welcome_storage.dart';
import '../data/name_clip.dart';
import 'active_visit_card.dart';
import 'hero_banner.dart';
import 'home_search_bar.dart';
import '../../visit/presentation/streak_popup.dart'; // adjust if it lives elsewhere
import '../../weather/presentation/weather_card.dart';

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
  String _ensuredKey = '';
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
          debugPrint('Could not open saved settings: $e');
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

  Future<void> _speakGreeting() async {
    final name = _latestName.trim();
    if (name.isEmpty || !mounted) return;
    final uid = _userId;
    await GreetingWelcomeStorage.seedFromAccount(uid, _latestCreatedAt);
    final isFirstGreeting = await GreetingWelcomeStorage.shouldPlayWelcome(uid);
    final closingAsset = isFirstGreeting
        ? AudioAssets.welcome
        : AudioAssets.welcomeBack;
    final clips = ref.read(nameClipProvider);

    String? namePath;
    if (uid.isNotEmpty) {
      namePath = await clips.cachedPath(uid, name);
      if (namePath == null && ref.read(isOnlineProvider)) {
        try {
          await clips.ensure(uid, name).timeout(const Duration(seconds: 5));
          namePath = await clips.cachedPath(uid, name);
        } catch (_) {}
      }
    }
    if (!mounted) return;
    await _voice.playSequence([
      VoiceClip.asset(AudioAssets.greetingFor(_dayPeriod())),
      if (namePath != null) VoiceClip.file(namePath),
      VoiceClip.asset(closingAsset),
    ]);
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
      debugPrint('Could not save the broken streak flag: $e');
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
        if (p['birthdate'] == null || p['consented_at'] == null) {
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

    // First open of the app: greet as soon as the name has loaded.
    _latestName = name;
    _latestCreatedAt = createdAt;
    if (_kAutoGreeting && !_greetedThisLaunch && name.trim().isNotEmpty) {
      _greetedThisLaunch = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _speakGreeting());
    }

    final ensureKey = '$userId|${name.trim()}';
    if (online &&
        userId.isNotEmpty &&
        name.trim().isNotEmpty &&
        _ensuredKey != ensureKey) {
      _ensuredKey = ensureKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final clips = ref.read(nameClipProvider);
          unawaited(clips.cleanupLegacy(userId));
          unawaited(clips.ensure(userId, name));
        }
      });
    }

    // Banner size, used to decide how much green sits behind it.
    final pad = Responsive.horizontalPadding(context) + 2;
    final bannerH =
        (MediaQuery.sizeOf(context).width - pad * 2) * HeroBanner.aspect;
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

    return Scaffold(
      backgroundColor: AppColors.background,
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
                onSpeak: _speakGreeting,
                onProfile: userId.isEmpty
                    ? null
                    : () => context.push('/u/$userId'),
              ),
            ),
          ],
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

class _Header extends StatelessWidget {
  final String name;
  final VoidCallback? onProfile;
  final VoidCallback? onSpeak;

  const _Header({
    super.key,
    required this.name,
    required this.onProfile,
    this.onSpeak,
  });

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    final firstName = trimmed.isEmpty
        ? ''
        : trimmed.split(RegExp(r'\s+')).first;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Responsive.horizontalPadding(context) + 2,
          Responsive.size(context, 10),
          Responsive.horizontalPadding(context) + 2,
          Responsive.size(context, 14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top bar: logo + name (left), bell + avatar (right)
            Row(
              children: [
                EcoWellLeafIcon(
                  size: Responsive.size(context, 26),
                  color: AppColors.mintGreen,
                ),
                SizedBox(width: Responsive.size(context, 8)),
                Expanded(
                  child: Text(
                    'EcoWell',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 22),
                      fontWeight: FontWeight.w700,
                      fontFamily: 'serif',
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),

                const AnnouncementBell(),

                // Tapping the avatar opens the signed-in user's profile.
                Semantics(
                  button: true,
                  label: 'Open your profile',
                  child: InkWell(
                    onTap: onProfile,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: Responsive.size(context, 38),
                      height: Responsive.size(context, 38),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.mintGreen,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: TextStyle(
                          color: const Color(0xFF143D2B),
                          fontWeight: FontWeight.w800,
                          fontSize: Responsive.fontSize(context, 16),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: Responsive.size(context, 10)),

            // Greeting: time of day + first name (generic until it is known).
            // Tap it to hear it read aloud.
            Builder(
              builder: (context) {
                final greeting = firstName.isEmpty
                    ? 'Welcome!'
                    : '${_greeting()}, $firstName';
                final canSpeak = firstName.isNotEmpty && onSpeak != null;
                return Semantics(
                  button: canSpeak,
                  label: canSpeak ? 'Hear your greeting' : null,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: canSpeak ? onSpeak : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        greeting,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: Responsive.fontSize(context, 16),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            SizedBox(height: Responsive.size(context, 12)),

            const HomeSearchBar(),
            // The hero banner is not here. It sits in HomeScreen.
          ],
        ),
      ),
    );
  }
}

// ───────────────── Streak row ─────────────────

/// One-line streak summary on Home. Tap it to open the streak pop-up.
/// It shows the streak the user has made, and says plainly when it is at
/// risk or has ended.
class _StreakRow extends StatelessWidget {
  final int streak; // already adjusted: 0 when the streak has ended
  final StreakStatus status;
  final String? timeLeft; // e.g. "5 h 20 min"
  final VoidCallback onTap;
  const _StreakRow({
    required this.streak,
    required this.status,
    required this.onTap,
    this.timeLeft,
  });

  String get _title {
    switch (status) {
      case StreakStatus.lost:
        return 'Streak ended';
      case StreakStatus.none:
        return 'Start your streak';
      default:
        if (streak <= 0) return 'Start your streak';
        return '$streak ${streak == 1 ? 'day' : 'days'} streak';
    }
  }

  String? get _subtitle {
    switch (status) {
      case StreakStatus.lost:
        return 'Visit today to start a new one';
      case StreakStatus.atRisk:
        return timeLeft == null
            ? 'Visit soon to keep it'
            : 'Visit within $timeLeft to keep it';
      case StreakStatus.doneToday:
        return timeLeft == null
            ? 'Done for today'
            : 'Done today · visit again within $timeLeft';
      case StreakStatus.none:
        return 'Visit a green space today';
      case StreakStatus.unknown:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lost = status == StreakStatus.lost;
    final subtitle = _subtitle;
    return Semantics(
      button: true,
      label: subtitle == null ? _title : '$_title. $subtitle',
      child: Material(
        color: lost ? AppColors.surfaceMuted : AppColors.orangeLight,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: Responsive.size(context, 14),
              vertical: Responsive.size(context, 11),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: lost
                    ? AppColors.cardBorder
                    : AppColors.streakOrange.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.local_fire_department,
                  color: lost ? AppColors.textTertiary : AppColors.streakOrange,
                  size: 26,
                ),
                SizedBox(width: Responsive.size(context, 10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: Responsive.fontSize(context, 15),
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 12),
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────── Offline and loading helpers ─────────────────

class _OfflineBanner extends StatelessWidget {
  final VoidCallback onRetry;
  const _OfflineBanner({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(Responsive.size(context, 12)),
      decoration: BoxDecoration(
        color: AppColors.orangeLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.streakOrange.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off, color: AppColors.streakOrange),
          SizedBox(width: Responsive.size(context, 10)),
          Expanded(
            child: Text(
              'No connection. Some content could not be loaded.',
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 12),
                color: AppColors.textPrimary,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Soft placeholder block shown where data is still loading.
class _LoadingBar extends StatelessWidget {
  final double height;
  const _LoadingBar({required this.height});

  @override
  Widget build(BuildContext context) {
    return Skeleton(height: height, borderRadius: BorderRadius.circular(16));
  }
}

/// Two placeholder place cards, shown while places load.
class _PlaceSkeleton extends StatelessWidget {
  const _PlaceSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const PlaceCardSkeleton(),
        SizedBox(height: Responsive.size(context, 14)),
        const PlaceCardSkeleton(),
      ],
    );
  }
}

// ───────────────── Sections ─────────────────

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  const _SectionHeader({required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _HomeScreenState._pad(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 18),
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            SizedBox(height: Responsive.size(context, 4)),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 12.5),
                height: 1.35,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ───────────────── Places (real green spaces + search) ─────────────────

class _PlacesSection extends ConsumerStatefulWidget {
  const _PlacesSection({this.searchQuery = '', this.searchResults = false});

  final String searchQuery;
  final bool searchResults;

  @override
  ConsumerState<_PlacesSection> createState() => _PlacesSectionState();
}

class _PlacesSectionState extends ConsumerState<_PlacesSection> {
  final Map<String, PlaceSocial> _placeSocial = {};
  final Set<String> _likingPlaces = {};
  bool _socialLoadFailed = false;

  CommunityRepository get _community => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _loadPlaceSocial();
  }

  PlaceSocial _socialFor(String placeId) =>
      _placeSocial[placeId] ??
      PlaceSocial(
        placeId: placeId,
        likeCount: 0,
        commentCount: 0,
        likedByMe: false,
      );

  Future<void> _loadPlaceSocial() async {
    try {
      final cached = await _community.readCachedPlaceSocial();
      if (mounted && cached != null) {
        setState(() {
          _placeSocial
            ..clear()
            ..addAll(cached);
        });
      }
    } catch (e) {
      debugPrint('Could not read cached place social data: $e');
    }

    try {
      final social = await _community.fetchPlaceSocial();
      if (!mounted) return;
      setState(() {
        _placeSocial
          ..clear()
          ..addAll(social);
        _socialLoadFailed = false;
      });
    } catch (e) {
      debugPrint('Home place social error: $e');
      if (mounted) setState(() => _socialLoadFailed = true);
    }
  }

  Future<void> _savePlaceSocialSnapshot() async {
    try {
      await _community.cachePlaceSocial(
        Map<String, PlaceSocial>.of(_placeSocial),
      );
    } catch (e) {
      debugPrint('Could not save place social cache: $e');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  bool _requireOnline() {
    if (ref.read(isOnlineProvider)) return true;
    _showMessage('This needs a connection. You are offline right now.');
    return false;
  }

  Future<void> _toggleLike(String placeId) async {
    if (!_requireOnline() || _likingPlaces.contains(placeId)) return;

    final previous = _socialFor(placeId);
    final liked = !previous.likedByMe;
    setState(() {
      _likingPlaces.add(placeId);
      _placeSocial[placeId] = previous.copyWith(
        likedByMe: liked,
        likeCount: previous.likeCount + (liked ? 1 : -1),
      );
    });

    try {
      await _community.setPlaceLike(placeId, liked);
      await _savePlaceSocialSnapshot();
    } catch (e) {
      debugPrint('Home place like error: $e');
      if (mounted) {
        setState(() => _placeSocial[placeId] = previous);
        _showMessage(
          'Could not update this like. Check the Supabase place-social setup.',
        );
      }
    } finally {
      if (mounted) setState(() => _likingPlaces.remove(placeId));
    }
  }

  void _openComments(String placeId) {
    if (!_requireOnline()) return;
    showPlaceCommentsSheet(
      context,
      placeId: placeId,
      onCountChanged: (count) {
        if (!mounted) return;
        setState(() {
          _placeSocial[placeId] = _socialFor(
            placeId,
          ).copyWith(commentCount: count);
        });
        unawaited(_savePlaceSocialSnapshot());
      },
    );
  }

  Future<void> _sharePlace(GreenSpace space) async {
    await showPlaceShareSheet(
      context,
      place: space,
      onShareToFeed: (caption) async {
        await _community.sharePlaceToFeed(placeId: space.id, caption: caption);
        if (mounted) _showMessage('Shared to your feed.');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final spacesAsync = ref.watch(greenSpacesProvider);

    return spacesAsync.when(
      loading: () => Padding(
        padding: _HomeScreenState._pad(context),
        child: const _PlaceSkeleton(),
      ),
      error: (e, _) => Padding(
        padding: _HomeScreenState._pad(context),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.searchResults
                    ? 'We couldn’t load places. Please try again.'
                    : 'Could not load places.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(greenSpacesProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (spaces) {
        final q = widget.searchQuery.trim().toLowerCase();
        final searching = widget.searchResults && q.isNotEmpty;
        final filtered = spaces.where((space) {
          if (!searching) return true;
          return space.name.toLowerCase().contains(q) ||
              space.categoryLabel.toLowerCase().contains(q) ||
              (space.address?.toLowerCase().contains(q) ?? false) ||
              (space.description?.toLowerCase().contains(q) ?? false);
        });
        final matches = searching
            ? filtered.toList()
            : filtered.take(5).toList();

        if (matches.isEmpty) {
          return Padding(
            padding: _HomeScreenState._pad(
              context,
            ).copyWith(top: Responsive.size(context, 24)),
            child: Column(
              children: [
                Icon(
                  searching ? Icons.search_off : Icons.park_outlined,
                  size: 44,
                  color: AppColors.textTertiary,
                ),
                SizedBox(height: Responsive.size(context, 10)),
                Text(
                  searching
                      ? 'No places match “${widget.searchQuery.trim()}”'
                      : 'No green spaces yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: Responsive.fontSize(context, 14),
                    color: AppColors.textPrimary,
                  ),
                ),
                if (searching) ...[
                  SizedBox(height: Responsive.size(context, 4)),
                  const Text(
                    'Try a place name, category, or address.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          );
        }

        final pad = _HomeScreenState._pad(context);
        final children = <Widget>[
          if (searching)
            Padding(
              padding: EdgeInsets.fromLTRB(
                pad.left,
                0,
                pad.right,
                Responsive.size(context, 10),
              ),
              child: Text(
                '${matches.length} ${matches.length == 1 ? 'place' : 'places'} found',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: Responsive.fontSize(context, 13),
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          if (_socialLoadFailed)
            Padding(
              padding: EdgeInsets.fromLTRB(
                pad.left,
                0,
                pad.right,
                Responsive.size(context, 10),
              ),
              child: Text(
                _placeSocial.isNotEmpty
                    ? 'Showing saved like and comment counts. Connect to update them.'
                    : 'Location likes and comments could not load. Check your connection and Supabase setup.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final s in matches)
            Padding(
              padding: EdgeInsets.only(
                left: pad.left,
                right: pad.right,
                bottom: Responsive.size(context, 16),
              ),
              child: _PlaceCard(
                name: s.name,
                category: s.categoryLabel,
                address: s.address,
                onTap: () => context.push<void>('/location/${s.id}', extra: s),
                rating: s.quietRatingCount > 0
                    ? s.quietScoreAvg?.toStringAsFixed(1)
                    : null,
                imageUrl: s.photoUrl,
                social: _socialFor(s.id),
                liking: _likingPlaces.contains(s.id),
                onLike: () => _toggleLike(s.id),
                onComments: () => _openComments(s.id),
                onShare: () => _sharePlace(s),
              ),
            ),
        ];
        return Column(children: children);
      },
    );
  }
}

/// Photo first, so the place sells itself. The quiet score sits on the photo,
/// the name and category sit below it, and the actions line up on the left.
class _PlaceCard extends StatelessWidget {
  final String name;
  final String category;
  final String? address;
  final VoidCallback onTap;
  final String? rating;
  final String? imageUrl;
  final PlaceSocial social;
  final bool liking;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;
  const _PlaceCard({
    required this.name,
    required this.category,
    required this.onTap,
    required this.social,
    required this.liking,
    required this.onLike,
    required this.onComments,
    required this.onShare,
    this.address,
    this.rating,
    this.imageUrl,
  });

  Widget _fallback() => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF8CE0C7), Color(0xFF2E7D8B)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
    child: const Center(
      child: Icon(Icons.park, color: Colors.white70, size: 48),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final addr = address?.trim() ?? '';
    final subtitle = addr.isEmpty ? category : '$category · $addr';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF143D2B).withValues(alpha: 0.07),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: Responsive.size(context, 176),
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  imageUrl == null
                      ? _fallback()
                      : CachedNetworkImage(
                          // Cached, so the places list still has photos offline.
                          imageUrl: imageUrl!,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => _fallback(),
                          errorWidget: (context, url, error) => _fallback(),
                        ),
                  if (rating != null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Semantics(
                        label: 'Quiet score $rating',
                        child: ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: AppColors.amberRating,
                                  size: 16,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  rating!,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                    fontSize: Responsive.fontSize(context, 12),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Quiet Score',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: Responsive.fontSize(
                                      context,
                                      10.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.size(context, 14),
                Responsive.size(context, 12),
                Responsive.size(context, 14),
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: Responsive.fontSize(context, 16),
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: Responsive.size(context, 3)),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        color: AppColors.primaryGreen,
                        size: 15,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: Responsive.fontSize(context, 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: Responsive.size(context, 6),
                vertical: Responsive.size(context, 4),
              ),
              child: Row(
                children: [
                  // Three equal slots: heart left, comment centered, share right.
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _CardAction(
                        tooltip: social.likedByMe
                            ? 'Unlike place'
                            : 'Like place',
                        onPressed: liking ? null : onLike,
                        count: social.likeCount,
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          transitionBuilder: (child, anim) =>
                              ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            social.likedByMe
                                ? Icons.favorite
                                : Icons.favorite_border,
                            key: ValueKey(social.likedByMe),
                            color: Colors.red,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.center,
                      child: _CardAction(
                        tooltip: 'Comments',
                        onPressed: onComments,
                        count: social.commentCount,
                        icon: const Icon(
                          Icons.chat_bubble_outline,
                          color: AppColors.forestDark,
                          size: 21,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: 'Share place',
                        onPressed: onShare,
                        icon: const Icon(
                          Icons.share_outlined,
                          color: AppColors.forestDark,
                          size: 21,
                        ),
                      ),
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

class _CardAction extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final int count;
  final Widget icon;
  const _CardAction({
    required this.tooltip,
    required this.onPressed,
    required this.count,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: Text('$count'),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
