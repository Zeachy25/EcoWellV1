import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../data/community_repository.dart';
import '../data/user_profile_repository.dart';
import '../domain/community_models.dart';
import 'user_avatar.dart';

/// "Liked by": everyone who liked [post], newest first, with a Follow
/// button for each. Anyone who can see the post can open it.
Future<void> showPostLikersSheet(
  BuildContext context, {
  required FeedPost post,
}) {
  return showEcoSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) =>
          _PostLikersSheet(post: post, scroll: scroll),
    ),
  );
}

class _PostLikersSheet extends ConsumerStatefulWidget {
  const _PostLikersSheet({required this.post, required this.scroll});

  final FeedPost post;
  final ScrollController scroll;

  @override
  ConsumerState<_PostLikersSheet> createState() => _PostLikersSheetState();
}

class _PostLikersSheetState extends ConsumerState<_PostLikersSheet> {
  static const _pageSize = 30;

  List<PostLiker> _likers = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _failed = false;
  final Set<String> _followBusy = {};

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final s = widget.scroll;
    if (!s.hasClients) return;
    if (s.position.pixels > s.position.maxScrollExtent - 300) _loadMore();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await _repo.fetchPostLikers(widget.post.id);
      if (!mounted) return;
      setState(() {
        _likers = list;
        _hasMore = list.length >= _pageSize;
        _loading = false;
      });
    } catch (e) {
      logDebug('Post likers error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _likers.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final list = await _repo.fetchPostLikers(
        widget.post.id,
        before: _likers.last.likedAt,
      );
      if (!mounted) return;
      setState(() {
        _likers = [..._likers, ...list];
        _hasMore = list.length >= _pageSize;
      });
    } catch (e) {
      logDebug('Post likers (more) error: $e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _replace(PostLiker u) {
    setState(() {
      _likers = [for (final x in _likers) x.id == u.id ? u : x];
    });
  }

  /// Shown at once, rolled back if the server refuses. The repository
  /// tells Explore and Home about the change (My Day row, suggestions).
  Future<void> _toggleFollow(PostLiker u) async {
    if (_followBusy.contains(u.id)) return;
    if (!ref.read(isOnlineProvider)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This needs a connection. You are offline right now.'),
        ),
      );
      return;
    }
    final follow = !u.following;
    _followBusy.add(u.id);
    _replace(u.copyWith(following: follow));
    try {
      await _repo.setFollow(u.id, follow);
      ref
        ..invalidate(userProfileProvider(u.id))
        ..invalidate(userProfileProvider(_repo.currentUserId));
    } catch (e) {
      logDebug('Follow from likers error: $e');
      if (mounted) {
        _replace(u);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update. Please try again.')),
        );
      }
    } finally {
      _followBusy.remove(u.id);
    }
  }

  /// Tap on a person: close this sheet, then open their profile.
  void _openProfile(String userId) {
    final navigator = Navigator.of(context);
    final router = GoRouter.of(context);
    navigator.pop();
    router.push('/u/$userId');
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final count = widget.post.likeCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Liked by '),
                TextSpan(
                  text: formatCount(count),
                  style: TextStyle(color: eco.textSecondary),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: eco.textPrimary,
            ),
          ),
        ),
        Divider(height: 1, color: eco.cardBorder),
        Expanded(child: _list(context)),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final eco = context.eco;
    if (_loading) {
      return ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.all(16),
        children: const [CommentsSkeleton()],
      );
    }
    if (_failed) {
      return ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Could not load the likes.', textAlign: TextAlign.center),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    }
    if (_likers.isEmpty) {
      return ListView(
        controller: widget.scroll,
        padding: const EdgeInsets.all(32),
        children: [
          Icon(Icons.favorite_border, size: 40, color: eco.textTertiary),
          const SizedBox(height: 8),
          Text(
            'No likes yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: eco.textSecondary),
          ),
        ],
      );
    }
    final me = _repo.currentUserId;
    return ListView.builder(
      controller: widget.scroll,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _likers.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _likers.length) return const AppLoadingFooter();
        final u = _likers[i];
        final isMe = u.id == me;
        return ListTile(
          onTap: () => _openProfile(u.id),
          leading: UserAvatar(name: u.name, url: u.avatarUrl, radius: 22),
          title: Text(
            isMe ? '${u.name} (you)' : u.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: eco.textPrimary,
            ),
          ),
          subtitle: Text(
            'Liked ${timeAgo(u.likedAt)}',
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
          trailing: isMe ? null : _FollowButton(
            following: u.following,
            onPressed: () => _toggleFollow(u),
          ),
        );
      },
    );
  }
}

class _FollowButton extends StatelessWidget {
  const _FollowButton({required this.following, required this.onPressed});

  final bool following;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const size = Size(96, 36);
    const shape = StadiumBorder();
    if (following) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: size,
          shape: shape,
          foregroundColor: context.eco.greenInk,
          side: BorderSide(color: context.eco.cardBorder),
        ),
        onPressed: onPressed,
        child: const Text('Following'),
      );
    }
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: size,
        maximumSize: const Size(120, 36),
        shape: shape,
        backgroundColor: AppColors.primaryGreen,
        foregroundColor: Colors.white,
      ),
      onPressed: onPressed,
      child: const Text('Follow'),
    );
  }
}
