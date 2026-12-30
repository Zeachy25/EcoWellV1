part of 'home_screen.dart';

// Liquid Glass Home: a photo of the suggested place behind frosted panels.

/// The photo at the top of Home (the suggested place), fading into the
/// dark page. It scrolls with the content.
class _GlassBackdrop extends StatelessWidget {
  const _GlassBackdrop({required this.photoUrl, required this.height});

  final String? photoUrl;
  final double height;

  static Widget _fallback() =>
      Image.asset('assets/images/f2.png', fit: BoxFit.cover);

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final url = photoUrl?.trim() ?? '';
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            url.isEmpty
                ? _fallback()
                : CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => _fallback(),
                    errorWidget: (_, _, _) => _fallback(),
                  ),
            // Dark: the photo fades into the dark page. Light: a dark tint
            // at the top keeps the white text readable, then it fades into
            // the light page.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: g.isDark
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.55, 1],
                        colors: [
                          const Color(0x26071410),
                          const Color(0x8C071410),
                          g.background,
                        ],
                      )
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.38, 0.58, 1],
                        colors: [
                          const Color(0x730A1E14),
                          const Color(0x2E0A1E14),
                          g.background.withValues(alpha: 0),
                          g.background,
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Height of the pinned top bar below the status bar.
const double _kTopBarHeight = 60;

/// Soft shadow that keeps white text readable on a bright photo.
const _photoTextShadow = [Shadow(color: Color(0x59000000), blurRadius: 10)];

/// EcoWell logo and name (left); search, notifications, settings and
/// the avatar (right). Pinned: it stays at the top while Home scrolls,
/// and turns into frosted glass once the page has moved under it (dark
/// glass in the dark theme, light glass with dark icons in the light one).
class _GlassTopBar extends StatelessWidget {
  const _GlassTopBar({
    required this.name,
    required this.avatarUrl,
    required this.onProfile,
    required this.searchOpen,
    required this.onSearch,
    required this.scroll,
    this.solid = false,
  });

  final String name;
  final String avatarUrl;
  final VoidCallback? onProfile;
  final bool searchOpen;
  final VoidCallback onSearch;

  /// Home's scroll position: the glass background fades in as it moves.
  final ScrollController scroll;

  /// Fully frosted from the start (search results have no photo behind).
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final topInset = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: scroll,
      builder: (context, _) {
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        final t = solid ? 1.0 : (offset / 80).clamp(0.0, 1.0);
        // Light theme: dark icons once the light glass is mostly in.
        final onLight = !g.isDark && t >= 0.5;
        final row = Padding(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context) + 2,
            topInset + 8,
            Responsive.horizontalPadding(context) + 2,
            8,
          ),
          child: SizedBox(
            height: _kTopBarHeight - 16,
            child: Row(
              children: [
                _LogoPill(onLight: onLight),
                const Spacer(),
                GlassIconButton(
                  tooltip: searchOpen ? 'Close search' : 'Search places',
                  icon: Icon(searchOpen ? Icons.close : Icons.search),
                  onPressed: onSearch,
                  onLight: onLight,
                ),
                const SizedBox(width: 8),
                _GlassCircle(
                  onLight: onLight,
                  child: AnnouncementBell(
                    iconColor: onLight ? g.text : Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                GlassIconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => context.push('/settings'),
                  onLight: onLight,
                ),
                const SizedBox(width: 8),
                _Avatar(
                  name: name,
                  url: avatarUrl,
                  onTap: onProfile,
                  onLight: onLight,
                ),
              ],
            ),
          ),
        );
        // Always the same widget tree, even when t is 0. Swapping the
        // wrapper in and out rebuilt the bell from scratch on every scroll
        // past the top, which made its unread count jump around.
        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20 * t, sigmaY: 20 * t),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: g.background.withValues(
                  alpha: (g.isDark ? 0.72 : 0.86) * t,
                ),
                border: Border(
                  bottom: BorderSide(
                    color: g.isDark
                        ? Colors.white.withValues(alpha: 0.10 * t)
                        : g.divider.withValues(alpha: t),
                  ),
                ),
              ),
              child: row,
            ),
          ),
        );
      },
    );
  }
}

/// The EcoWell logo and name in a frosted pill.
class _LogoPill extends StatelessWidget {
  const _LogoPill({required this.onLight});

  final bool onLight;

  @override
  Widget build(BuildContext context) {
    // Very narrow phones: the logo alone, so the bar never overflows.
    final showName = MediaQuery.sizeOf(context).width >= 350;
    return Semantics(
      label: 'EcoWell',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
            decoration: BoxDecoration(
              color: onLight ? Colors.white : const Color(0x1AFFFFFF),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: onLight
                    ? GlassPalette.light.divider
                    : const Color(0x2EFFFFFF),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/ecowell_logo.png',
                  width: 31,
                  height: 31,
                  errorBuilder: (_, _, _) => EcoWellLeafIcon(
                    size: 26,
                    color: context.glass.accent,
                  ),
                ),
                if (showName) ...[
                  const SizedBox(width: 8),
                  Text(
                    'EcoWell',
                    style: TextStyle(
                      color: onLight ? GlassPalette.light.text : Colors.white,
                      fontFamily: 'serif',
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Profile picture (or first letter); opens your profile.
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.name,
    required this.url,
    required this.onTap,
    required this.onLight,
  });

  final String name;
  final String url;
  final VoidCallback? onTap;
  final bool onLight;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    Widget letter() => Center(
      child: Text(
        initial,
        style: TextStyle(
          color: onLight ? GlassPalette.light.text : Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    );
    return Semantics(
      button: true,
      label: 'Open your profile',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: onLight
                ? GlassPalette.light.chipFill
                : const Color(0x1FFFFFFF),
          ),
          foregroundDecoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: onLight
                  ? GlassPalette.light.divider
                  : const Color(0x66FFFFFF),
              width: 1.5,
            ),
          ),
          child: ClipOval(
            child: url.isEmpty
                ? letter()
                : CachedNetworkImage(
                    imageUrl: url,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => letter(),
                    errorWidget: (_, _, _) => letter(),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Frosted circle around a widget that brings its own button (the bell).
class _GlassCircle extends StatelessWidget {
  const _GlassCircle({required this.child, required this.onLight});

  final Widget child;
  final bool onLight;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: onLight ? Colors.white : const Color(0x1FFFFFFF),
          ),
          foregroundDecoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: onLight
                  ? GlassPalette.light.divider
                  : const Color(0x33FFFFFF),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// "☀ 29° · Clear | Forecast ›": opens the Weather outlook. It sits on the
/// photo, so it is white glass in both themes.
class _WeatherPill extends ConsumerWidget {
  const _WeatherPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(weatherProvider).value;
    if (w == null) return const SizedBox(height: 34);
    final g = context.glass;
    return Semantics(
      button: true,
      label:
          '${w.tempC.round()} degrees, ${w.description}. Open the weather '
          'forecast',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Material(
            color: g.isDark ? const Color(0x1FFFFFFF) : const Color(0x33FFFFFF),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: g.isDark
                    ? const Color(0x38FFFFFF)
                    : const Color(0x59FFFFFF),
              ),
            ),
            child: InkWell(
              onTap: () => context.push('/weather'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(w.icon, size: 18, color: const Color(0xFFF2C94C)),
                    const SizedBox(width: 7),
                    Text(
                      '${w.tempC.round()}° · ${w.description}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '|',
                        style: TextStyle(color: Color(0x8CFFFFFF)),
                      ),
                    ),
                    Text(
                      'Forecast',
                      style: TextStyle(
                        color: g.photoAccent,
                        fontWeight: g.isDark
                            ? FontWeight.w700
                            : FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: g.photoAccent),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Good morning, / Alex" and the best time to go outside. Tap the
/// greeting to hear it. White on the photo in both themes.
class _GlassGreeting extends ConsumerWidget {
  const _GlassGreeting({required this.name, required this.onSpeak});

  final String name;
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = name.trim().isEmpty
        ? ''
        : name.trim().split(RegExp(r'\s+')).first;
    final hours = ref.watch(weatherForecastProvider).value?.hourly;
    final current = ref.watch(weatherProvider).value;
    // The user's own visit times and stress results pick among the hours
    // the weather allows (weather alone until they have enough visits).
    final habits = ref.watch(visitHabitsProvider).value;
    final line =
        (hours == null
            ? null
            : bestTimeLine(hours, DateTime.now(), habits) ??
                  // Evening: no good hour left today.
                  bestTimeTomorrow(hours, DateTime.now())) ??
        (current == null ? null : shortWeatherTip(current));
    final canSpeak = first.isNotEmpty && onSpeak != null;
    final shadows = context.glass.isDark ? null : _photoTextShadow;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: canSpeak,
          label: canSpeak ? 'Hear your greeting' : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: canSpeak ? onSpeak : null,
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: Colors.white,
                  fontSize: Responsive.fontSize(context, 34),
                  fontWeight: FontWeight.w300,
                  height: 1.1,
                  shadows: shadows,
                ),
                children: [
                  TextSpan(
                    text: first.isEmpty
                        ? 'Welcome!'
                        : '${greetingFor(DateTime.now())},\n',
                  ),
                  if (first.isNotEmpty)
                    TextSpan(
                      text: first,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (line != null) ...[
          SizedBox(height: Responsive.size(context, 10)),
          Text(
            line,
            style: TextStyle(
              color: const Color(0xF2FFFFFF),
              fontSize: Responsive.fontSize(context, 14),
              shadows: shadows,
            ),
          ),
        ],
      ],
    );
  }
}

/// Streak and visits this week, side by side.
class _GlassStatTiles extends StatelessWidget {
  const _GlassStatTiles({
    required this.streak,
    required this.status,
    required this.timeLeft,
    required this.visitsThisWeek,
    required this.onStreak,
    required this.onVisits,
  });

  final int streak;
  final StreakStatus status;
  final String? timeLeft;
  final int? visitsThisWeek;
  final VoidCallback onStreak;
  final VoidCallback onVisits;

  String get _streakLabel {
    switch (status) {
      case StreakStatus.lost:
        return 'Streak ended';
      case StreakStatus.none:
      case StreakStatus.unknown:
        return 'Visit today to start';
      case StreakStatus.doneToday:
        return 'Streak · done today';
      case StreakStatus.atRisk:
        return timeLeft == null
            ? 'Streak · visit soon'
            : 'Streak · $timeLeft left';
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final lost = status == StreakStatus.lost;
    Widget tile({
      required IconData icon,
      required Color color,
      required String value,
      required String unit,
      required String label,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: GlassPanel(
          blur: true,
          onTap: onTap,
          semanticLabel: '$value $unit. $label',
          child: Row(
            children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: value,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: ' $unit',
                            style: TextStyle(
                              fontSize: 13,
                              color: g.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      style: TextStyle(color: g.text, height: 1),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: g.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        tile(
          icon: Icons.local_fire_department,
          color: lost
              ? g.textTertiary
              : (g.isDark ? const Color(0xFFFF9A5A) : const Color(0xFFE8762E)),
          value: '$streak',
          unit: streak == 1 ? 'day' : 'days',
          label: _streakLabel,
          onTap: onStreak,
        ),
        const SizedBox(width: 12),
        tile(
          icon: Icons.eco,
          color: g.accent,
          value: visitsThisWeek == null ? '–' : '$visitsThisWeek',
          // "3 visits / This week": a plain count of green space visits
          // since Monday (no "of 7", which read as a goal or as days).
          unit: visitsThisWeek == 1 ? 'visit' : 'visits',
          label: 'This week',
          onTap: onVisits,
        ),
      ],
    );
  }
}

/// "NEAREST GREEN SPACE · Mati Forest Park · 350 m away · Quiet 4.9" with a
/// go arrow.
class _NearestPlace extends StatelessWidget {
  const _NearestPlace({required this.place, required this.distance});

  final GreenSpace place;
  final double? distance;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final meta = [
      if (distance != null) '${formatDistance(distance!)} away',
      if (place.quietScoreAvg != null && place.quietRatingCount > 0)
        'Quiet ${place.quietScoreAvg!.toStringAsFixed(1)}',
      place.categoryLabel,
    ].join(' · ');
    return GlassPanel(
      blur: true,
      onTap: () => context.push<void>('/location/${place.id}', extra: place),
      semanticLabel: '${distance == null ? 'Green space to try' : 'Nearest green space'}: '
          '${place.name}. $meta',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // Without a location it is not the nearest, just a good
                  // one to try.
                  distance == null
                      ? 'GREEN SPACE TO TRY'
                      : 'NEAREST GREEN SPACE',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w800,
                    color: g.accent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  place.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: g.text,
                  ),
                ),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: g.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(shape: BoxShape.circle, color: g.accent),
            child: Icon(Icons.arrow_forward, color: g.onAccent),
          ),
        ],
      ),
    );
  }
}

/// Section title on the page.
class _GlassHeading extends StatelessWidget {
  const _GlassHeading(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 18),
            fontWeight: g.isDark ? FontWeight.w600 : FontWeight.w700,
            color: g.text,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 12.5),
              color: g.isDark ? g.textTertiary : g.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}