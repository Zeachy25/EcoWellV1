part of 'home_screen.dart';

// The Home header (greeting, search, streak) and small shared Home pieces.

class _Header extends StatelessWidget {
  final String name;

  /// The profile picture; empty shows the first letter instead.
  final String avatarUrl;
  final VoidCallback? onProfile;
  final VoidCallback? onSpeak;

  const _Header({
    super.key,
    required this.name,
    this.avatarUrl = '',
    required this.onProfile,
    this.onSpeak,
  });

  static Widget _initialText(BuildContext context, String initial) => Text(
    initial,
    style: TextStyle(
      color: const Color(0xFF143D2B),
      fontWeight: FontWeight.w800,
      fontSize: Responsive.fontSize(context, 16),
    ),
  );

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
            // Top bar: logo + name (left), bell + settings + avatar (right)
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

                IconButton(
                  tooltip: 'Settings',
                  onPressed: () => context.push('/settings'),
                  icon: Transform.translate(
                    offset: const Offset(-6, 0),
                    child: const Icon(
                      Icons.settings_outlined,
                      color: Colors.white,
                    ),
                  ),
                ),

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
                      clipBehavior: Clip.antiAlias,
                      // The profile picture, or the first letter while it
                      // loads, if it fails, or when there is none.
                      child: avatarUrl.isEmpty
                          ? _initialText(context, initial)
                          : CachedNetworkImage(
                              imageUrl: avatarUrl,
                              width: Responsive.size(context, 38),
                              height: Responsive.size(context, 38),
                              fit: BoxFit.cover,
                              placeholder: (context, _) =>
                                  _initialText(context, initial),
                              errorWidget: (context, _, _) =>
                                  _initialText(context, initial),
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
        color: lost ? context.eco.surfaceMuted : context.eco.orangeLight,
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
                    ? context.eco.cardBorder
                    : AppColors.streakOrange.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.local_fire_department,
                  color: lost ? context.eco.textTertiary : AppColors.streakOrange,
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
                          color: context.eco.textPrimary,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: Responsive.fontSize(context, 12),
                            color: context.eco.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: context.eco.textSecondary),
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
        color: context.eco.orangeLight,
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
                color: context.eco.textPrimary,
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
              color: context.eco.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            SizedBox(height: Responsive.size(context, 4)),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 12.5),
                height: 1.35,
                color: context.eco.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ───────────────── Places (real green spaces + search) ─────────────────
