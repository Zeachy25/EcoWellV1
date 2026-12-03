part of 'user_profile_screen.dart';

// Widgets of the profile screen.

/// Full-screen state used when the profile cannot be shown.
class _ProfileMessage extends StatelessWidget {
  const _ProfileMessage({
    required this.icon,
    required this.text,
    this.buttonLabel,
    this.onPressed,
  });

  final IconData icon;
  final String text;
  final String? buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.mintGreen),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (buttonLabel != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onPressed, child: Text(buttonLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

enum _MenuAction { edit, help }

/// Top of the profile: cover photo (fading into the page) with round
/// buttons on it, the profile picture overlapping its bottom edge, then
/// name, joined date, bio, the three counts and Edit profile / Follow.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.profile,
    required this.isMe,
    required this.postCount,
    required this.onEdit,
    required this.onHelp,
    required this.onFollow,
    required this.onFollowers,
    required this.onFollowing,
    required this.onAvatar,
    required this.onCover,
    required this.onCoverMenu,
    this.hasMyDay = false,
  });

  final UserProfile profile;
  final bool isMe;
  final int postCount;
  final VoidCallback onEdit;
  final VoidCallback onHelp;
  final VoidCallback onFollow;

  /// Open the Followers / Following lists.
  final VoidCallback onFollowers;
  final VoidCallback onFollowing;

  /// Tap on the profile picture (menu or full view, see
  /// ProfilePhotoActions), on the cover (full view), and on the camera
  /// button of your own cover (cover menu).
  final VoidCallback onAvatar;
  final VoidCallback onCover;
  final VoidCallback onCoverMenu;

  /// This person has an active My Day: a colored ring around the picture.
  final bool hasMyDay;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final pad = Responsive.horizontalPadding(context);
    final coverH = Responsive.size(context, 250);
    final avatarR = Responsive.size(context, 58);
    final ring = avatarR + 7;
    final cover = profile.coverUrl;
    final canPop = Navigator.of(context).canPop();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The status bar sits on the cover photo: light icons.
        StatusBarStyle(
          darkBackground: true,
          child: SizedBox(
            height: coverH + ring,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Cover photo, or the green placeholder until one is set.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: coverH,
                  child: GestureDetector(
                    onTap: onCover,
                    child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF1B4D36), Color(0xFF38B289)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: cover == null || cover.isEmpty
                        ? null
                        : CachedNetworkImage(
                            imageUrl: cover,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const SizedBox.shrink(),
                          ),
                  ),
                  ),
                ),
                // Fade the bottom of the cover into the page.
                Positioned(
                  left: 0,
                  right: 0,
                  top: coverH - 110,
                  height: 110,
                  // Only a look: taps go through to the cover.
                  child: IgnorePointer(
                    child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          eco.background.withValues(alpha: 0),
                          eco.background,
                        ],
                      ),
                    ),
                  ),
                  ),
                ),
                // Back, change cover, more.
                Positioned(
                  left: pad,
                  right: pad,
                  top: MediaQuery.paddingOf(context).top + 8,
                  child: Row(
                    children: [
                      if (canPop)
                        _OverlayButton(
                          icon: Icons.arrow_back,
                          tooltip: 'Back',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                      const Spacer(),
                      if (isMe) ...[
                        _OverlayButton(
                          icon: Icons.photo_camera_outlined,
                          tooltip: 'Cover photo',
                          onTap: onCoverMenu,
                        ),
                        const SizedBox(width: 10),
                        PopupMenuButton<_MenuAction>(
                          tooltip: 'Account',
                          onSelected: (a) {
                            switch (a) {
                              case _MenuAction.edit:
                                onEdit();
                              case _MenuAction.help:
                                onHelp();
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: _MenuAction.edit,
                              child: Row(
                                children: [
                                  Icon(Icons.edit_outlined, size: 20),
                                  SizedBox(width: 10),
                                  Text('Edit profile'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: _MenuAction.help,
                              child: Row(
                                children: [
                                  Icon(Icons.support_agent, size: 20),
                                  SizedBox(width: 10),
                                  Text('Need help now'),
                                ],
                              ),
                            ),
                          ],
                          child: const _OverlayButton(
                            icon: Icons.more_horiz,
                            tooltip: null,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // Profile picture overlapping the cover's bottom edge.
                // A My Day shows as a colored ring; tap for the menu
                // (yours) or the My Day / photo (someone else's).
                Positioned(
                  left: pad,
                  bottom: 0,
                  child: Semantics(
                    button: true,
                    label: isMe
                        ? 'Profile picture options'
                        : hasMyDay
                        ? 'Open ${profile.name}\'s My Day'
                        : 'See profile picture',
                    child: GestureDetector(
                      onTap: onAvatar,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: EdgeInsets.all(hasMyDay ? 3.5 : 2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: hasMyDay ? null : AppColors.mintGreen,
                              gradient: hasMyDay
                                  ? const SweepGradient(
                                      colors: [
                                        Color(0xFF8DE2C8),
                                        Color(0xFF38B289),
                                        Color(0xFFFFB347),
                                        Color(0xFF38B289),
                                        Color(0xFF8DE2C8),
                                      ],
                                    )
                                  : null,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: eco.background,
                              ),
                              child: UserAvatar(
                                name: profile.name,
                                url: profile.avatarUrl,
                                radius: avatarR,
                              ),
                            ),
                          ),
                          if (isMe)
                            Positioned(
                              right: 4,
                              bottom: 4,
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: eco.surface,
                                  border: Border.all(
                                    color: eco.background,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  Icons.photo_camera_outlined,
                                  size: 18,
                                  color: eco.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 14, pad, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.name,
                style: TextStyle(
                  fontSize: Responsive.fontSize(context, 32),
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                  color: eco.textPrimary,
                ),
              ),
              if (profile.joinedAt != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 15,
                      color: AppColors.mintGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Joined ${formatMonthYear(profile.joinedAt!)}',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 14),
                        color: eco.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              if (profile.bio != null)
                Text(
                  profile.bio!,
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 15),
                    height: 1.45,
                    color: eco.textPrimary,
                  ),
                )
              else if (isMe)
                InkWell(
                  onTap: onEdit,
                  child: Text(
                    'Add a bio...',
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 15),
                      fontWeight: FontWeight.w700,
                      color: AppColors.mintGreen,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    horizontal: BorderSide(color: eco.cardBorder),
                  ),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      _Count(value: postCount, label: 'Posts', one: 'Post'),
                      VerticalDivider(width: 1, color: eco.cardBorder),
                      _Count(
                        value: profile.followerCount,
                        label: 'Followers',
                        one: 'Follower',
                        onTap: onFollowers,
                      ),
                      VerticalDivider(width: 1, color: eco.cardBorder),
                      _Count(
                        value: profile.followingCount,
                        label: 'Following',
                        one: 'Following',
                        onTap: onFollowing,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _MainButton(
                profile: profile,
                isMe: isMe,
                onEdit: onEdit,
                onFollow: onFollow,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Edit profile (yours) or Follow / Following (someone else's).
class _MainButton extends StatelessWidget {
  const _MainButton({
    required this.profile,
    required this.isMe,
    required this.onEdit,
    required this.onFollow,
  });

  final UserProfile profile;
  final bool isMe;
  final VoidCallback onEdit;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    const size = Size.fromHeight(46);
    const shape = StadiumBorder();
    const textStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w800);
    if (isMe) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: size,
          shape: shape,
          backgroundColor: AppColors.mintGreen,
          // Dark text on mint reads well in both themes.
          foregroundColor: const Color(0xFF0F1A14),
          textStyle: textStyle,
        ),
        onPressed: onEdit,
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Edit profile'),
      );
    }
    if (profile.followedByMe) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: size,
          shape: shape,
          foregroundColor: context.eco.greenInk,
          side: BorderSide(color: context.eco.cardBorder, width: 1.5),
          textStyle: textStyle,
        ),
        onPressed: onFollow,
        icon: const Icon(Icons.check, size: 18),
        label: const Text('Following'),
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: size,
        shape: shape,
        backgroundColor: AppColors.primaryGreen,
        foregroundColor: Colors.white,
        textStyle: textStyle,
      ),
      onPressed: onFollow,
      icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
      label: const Text('Follow'),
    );
  }
}

/// "8 / Posts" in the counts row.
class _Count extends StatelessWidget {
  const _Count({
    required this.value,
    required this.label,
    required this.one,
    this.onTap,
  });

  final int value;
  final String label;

  /// Label for exactly one ("1 Follower").
  final String one;

  /// Opens the matching list (Followers / Following); null for Posts.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final column = Column(
        children: [
          Text(
            formatCount(value),
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 22),
              fontWeight: FontWeight.w800,
              color: context.eco.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value == 1 ? one : label,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 13),
              color: onTap == null
                  ? context.eco.textSecondary
                  : context.eco.accent,
              fontWeight: onTap == null ? null : FontWeight.w700,
            ),
          ),
        ],
      );
    return Expanded(
      child: onTap == null
          ? column
          : Semantics(
              button: true,
              label: '${formatCount(value)} ${value == 1 ? one : label}',
              excludeSemantics: true,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: column,
              ),
            ),
    );
  }
}

/// Round dark button that stays readable on any cover photo. With a null
/// [onTap] it is only the look (used as a menu button's child).
class _OverlayButton extends StatelessWidget {
  const _OverlayButton({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final circle = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.45),
      ),
      child: Icon(icon, color: Colors.white, size: 22),
    );
    if (onTap == null) return circle;
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: circle,
        ),
      ),
    );
  }
}
