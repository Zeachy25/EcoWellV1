import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/glass.dart';
import '../data/community_repository.dart';
import '../data/user_profile_repository.dart';
import '../domain/community_models.dart';
import 'home_widgets.dart';
import 'user_avatar.dart';

/// "Suggested" / "Who to Follow": people you may want to follow, with
/// Follow and Remove buttons. Used on Home and on Explore.
class SuggestedUsersSection extends ConsumerStatefulWidget {
  const SuggestedUsersSection({
    super.key,
    this.title = 'Suggested',
    this.onSeeAll,
    this.onFollowChanged,
    this.compact = false,
  });

  final String title;

  /// A row of round avatars with a small follow button on each (the
  /// Liquid Glass Home) instead of the larger cards.
  final bool compact;
  final VoidCallback? onSeeAll;
  final ValueChanged<SuggestedUser>? onFollowChanged;

  @override
  ConsumerState<SuggestedUsersSection> createState() =>
      _SuggestedUsersSectionState();
}

class _SuggestedUsersSectionState extends ConsumerState<SuggestedUsersSection> {
  List<SuggestedUser>? _users;
  bool _loading = true;
  bool _failed = false;
  int _loadRequest = 0;
  StreamSubscription<FollowChange>? _followSubscription;

  @override
  void initState() {
    super.initState();
    _followSubscription = ref
        .read(communityRepositoryProvider)
        .followChanges
        .listen(_handleFollowChanged);
    _load();
  }

  @override
  void dispose() {
    _followSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await ref.read(communityRepositoryProvider).fetchSuggested();
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } catch (e) {
      // The section shows its own "could not load" state.
      logDebug('Suggested users failed: $e');
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _handleFollowChanged(FollowChange change) {
    if (!mounted) return;
    if (change.following) {
      setState(() {
        _users = _users?.where((user) => user.id != change.userId).toList();
      });
    } else {
      _load();
    }
  }

  Future<void> _toggleFollow(SuggestedUser u) async {
    final now = !u.following;
    final updated = u.copyWith(
      following: now,
      followers: u.followers + (now ? 1 : -1),
    );
    _replace(updated);
    try {
      final repo = ref.read(communityRepositoryProvider);
      await repo.setFollow(u.id, now);
      ref
        ..invalidate(userProfileProvider(u.id))
        ..invalidate(userProfileProvider(repo.currentUserId));
      widget.onFollowChanged?.call(updated);
    } catch (e) {
      logDebug('Follow change failed: $e');
      _replace(u); // put it back
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update. Please try again.')),
      );
    }
  }

  void _replace(SuggestedUser u) {
    final list = _users;
    if (list == null || !mounted) return;
    setState(() {
      _users = [for (final x in list) x.id == u.id ? u : x];
    });
  }

  void _remove(SuggestedUser u) {
    setState(() => _users = _users?.where((x) => x.id != u.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;

    Widget body;
    if (_loading) {
      body = SizedBox(
        height: 80,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 3,
          separatorBuilder: (_, _) =>
              SizedBox(width: Responsive.size(context, 12)),
          itemBuilder: (_, _) => const _SuggestedCardSkeleton(),
        ),
      );
    } else if (_failed) {
      body = Row(
        children: [
          const Expanded(child: Text('Could not load suggestions.')),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    } else if (users == null || users.isEmpty) {
      body = Text(
        'No suggestions yet. Invite friends to join EcoWell!',
        style: TextStyle(
          color: context.eco.textSecondary,
          fontSize: Responsive.fontSize(context, 13),
        ),
      );
    } else if (widget.compact) {
      body = SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: users.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, i) => _CompactSuggested(
            user: users[i],
            onFollow: () => _toggleFollow(users[i]),
          ),
        ),
      );
    } else {
      body = SizedBox(
        height: Responsive.size(context, 212),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: users.length,
          separatorBuilder: (_, _) =>
              SizedBox(width: Responsive.size(context, 12)),
          itemBuilder: (context, i) => IntrinsicHeight(
            child: _SuggestedCard(
              user: users[i],
              onFollow: () => _toggleFollow(users[i]),
              onRemove: () => _remove(users[i]),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: widget.title,
          actionLabel: widget.onSeeAll == null ? null : 'See All',
          onAction: widget.onSeeAll,
        ),
        SizedBox(height: Responsive.size(context, 12)),
        body,
      ],
    );
  }
}

/// Round avatar, first name, and a small + / ✓ button to follow.
class _CompactSuggested extends StatelessWidget {
  const _CompactSuggested({required this.user, required this.onFollow});

  final SuggestedUser user;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final first = user.name.trim().split(RegExp(r'\s+')).first;
    return SizedBox(
      width: 64,
      child: Column(
        children: [
          SizedBox(
            width: 60,
            height: 60,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  button: true,
                  label: 'Open ${user.name}\'s profile',
                  excludeSemantics: true,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => context.push('/u/${user.id}'),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: g.accent.withValues(alpha: 0.5),
                          width: 2,
                        ),
                      ),
                      child: UserAvatar(
                        name: user.name,
                        url: user.avatarUrl,
                        radius: 26,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Tooltip(
                    message: user.following
                        ? 'Following ${user.name}'
                        : 'Follow ${user.name}',
                    child: Material(
                      color: user.following
                          ? const Color(0xFF2E9E6E)
                          : g.accent,
                      shape: CircleBorder(
                        side: BorderSide(color: g.background, width: 2),
                      ),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onFollow,
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: Icon(
                            user.following ? Icons.check : Icons.add,
                            size: 16,
                            color: user.following
                                ? Colors.white
                                : g.onAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: Responsive.fontSize(context, 12),
              color: context.eco.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestedCard extends StatelessWidget {
  const _SuggestedCard({
    required this.user,
    required this.onFollow,
    required this.onRemove,
  });

  final SuggestedUser user;
  final VoidCallback onFollow;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(Responsive.radius(context, 16)),
      onTap: () => context.push('/u/${user.id}'),
      child: Container(
        width: Responsive.size(context, 148),
        height: double.infinity,
        padding: EdgeInsets.all(Responsive.size(context, 12)),
        decoration: BoxDecoration(
          color: context.eco.surface,
          borderRadius: BorderRadius.circular(Responsive.radius(context, 16)),
          border: Border.all(color: context.eco.cardBorder),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            UserAvatar(
              name: user.name,
              url: user.avatarUrl,
              radius: Responsive.size(context, 26),
              ring: true,
            ),
            const Spacer(),
            Text(
              user.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: Responsive.fontSize(context, 13),
                color: context.eco.textPrimary,
              ),
            ),
            Text(
              '${formatCount(user.followers)} '
              '${user.followers == 1 ? 'Follower' : 'Followers'}',
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 11),
                color: context.eco.textSecondary,
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 30,
              child: user.following
                  ? OutlinedButton(
                      onPressed: onFollow,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: AppColors.streakOrange,
                        side: const BorderSide(color: AppColors.streakOrange),
                      ),
                      child: const Text(
                        'Following',
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  : FilledButton(
                      onPressed: onFollow,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        backgroundColor: AppColors.streakOrange,
                      ),
                      child: const Text(
                        'Follow',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 30,
              child: OutlinedButton(
                onPressed: onRemove,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: context.eco.textSecondary,
                  side: BorderSide(color: context.eco.cardBorder),
                ),
                child: const Text('Remove', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestedCardSkeleton extends StatelessWidget {
  const _SuggestedCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: Responsive.size(context, 148),
      height: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: context.eco.surface,
        borderRadius: BorderRadius.circular(Responsive.radius(context, 16)),
        border: Border.all(color: context.eco.cardBorder),
      ),
      child: Row(
        children: [
          const SkeletonCircle(size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonLine(width: 80, height: 10),
                const SizedBox(height: 5),
                const SkeletonLine(width: 60, height: 8),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Skeleton(
                        height: 18,
                        borderRadius: BorderRadius.all(Radius.circular(9)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Skeleton(
                        height: 18,
                        borderRadius: BorderRadius.all(Radius.circular(9)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
