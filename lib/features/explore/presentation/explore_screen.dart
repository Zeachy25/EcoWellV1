import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../community/data/community_repository.dart';
import '../../community/domain/community_models.dart';
import '../../community/presentation/create_my_day_screen.dart';
import '../../community/presentation/my_day_row.dart';
import '../../community/presentation/my_day_viewer.dart';
import '../../community/presentation/post_actions.dart';
import '../../community/presentation/post_card.dart';
import '../../community/presentation/suggested_users_section.dart';
import '../../home/data/profile_providers.dart';
import 'trending_places_section.dart';

/// Explore: a community feed of posts from EcoWell users.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen>
    with PostActions<ExploreScreen> {
  static const _pageSize = 20;

  final _scroll = ScrollController();
  List<FeedPost> _posts = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _failed = false;
  bool _followingOnly = false;
  /// Bumped by pull-to-refresh so the trending row and the suggestions
  /// load again.
  int _refreshKey = 0;
  List<MyDayStory> _stories = [];
  List<FollowedUser> _following = [];
  int _followingRequest = 0;
  StreamSubscription<FollowChange>? _followSubscription;

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
    _loadStories();
    _loadFollowing();
    _followSubscription = _repo.followChanges.listen((_) {
      _loadFollowing();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _followSubscription?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await _repo.fetchFeed(followingOnly: _followingOnly);
      if (!mounted) return;
      setState(() {
        _posts = list;
        _hasMore = list.length >= _pageSize;
        _loading = false;
      });
    } catch (e) {
      logDebug('Feed error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _posts.isEmpty || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final list = await _repo.fetchFeed(
        before: _posts.last.createdAt,
        followingOnly: _followingOnly,
      );
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...list];
        _hasMore = list.length >= _pageSize;
      });
    } catch (e) {
      logDebug('Feed (more) error: $e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshKey++);
    await Future.wait([_load(), _loadStories(), _loadFollowing()]);
  }

  void _setFilter(bool followingOnly) {
    if (_followingOnly == followingOnly) return;
    setState(() => _followingOnly = followingOnly);
    _load();
  }

  // ---- post actions (see PostActions) ------------------------------------

  @override
  FeedPost? postById(String id) {
    for (final p in _posts) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  void replacePost(FeedPost post) {
    if (!mounted) return;
    setState(() {
      _posts = [for (final p in _posts) p.id == post.id ? post : p];
    });
  }

  @override
  void removePost(FeedPost post) {
    setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
  }

  @override
  void onPostShared() => _load();

  /// Actions that write to the server wait for the connection.
  @override
  bool canWritePosts() {
    if (ref.read(isOnlineProvider)) return true;
    postMessage('This needs a connection. You are offline right now.');
    return false;
  }

  Future<void> _loadStories() async {
    try {
      final list = await _repo.fetchMyDayStories();
      if (!mounted) return;
      setState(() => _stories = list);
    } catch (e) {
      logDebug('My Day error: $e');
    }
  }

  Future<void> _loadFollowing() async {
    final request = ++_followingRequest;
    try {
      final list = await _repo.fetchFollowing();
      if (!mounted || request != _followingRequest) return;
      setState(() => _following = list);
    } catch (e) {
      logDebug('Following error: $e');
    }
  }

  void _applyFollowChange(SuggestedUser user) {
    if (!mounted) return;
    setState(() {
      if (user.following) {
        if (_following.any((followed) => followed.id == user.id)) return;
        _following = [
          ..._following,
          FollowedUser(id: user.id, name: user.name, avatarUrl: user.avatarUrl),
        ];
      } else {
        _following = _following
            .where((followed) => followed.id != user.id)
            .toList();
      }
    });
  }

  /// Tap on someone you follow: their My Day if they have one active,
  /// otherwise their profile with the posts they shared.
  void _openFollowedUser(FollowedUser user) {
    for (final s in _stories) {
      if (s.userId == user.id) {
        _openStory(s);
        return;
      }
    }
    context.push('/u/${user.id}');
  }

  Future<void> _openStory(MyDayStory story) async {
    final index = _stories.indexOf(story);
    if (index < 0) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MyDayViewer(stories: _stories, initialIndex: index),
      ),
    );
    unawaited(_loadStories()); // refresh rings and view counts
  }

  /// "Share a moment from your visit" adds to My Day (not to the feed).
  Future<void> _createMyDay() async {
    if (!canWritePosts()) return;
    final created = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const CreateMyDayScreen()),
    );
    if (created == true) {
      postMessage('Added to your My Day.');
      unawaited(_loadStories());
    }
  }

  Future<void> _create() async {
    if (!canWritePosts()) return;
    final created = await context.push<bool>('/post/new');
    if (created == true) {
      postMessage('Your post is live.');
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final p = profile.hasValue ? profile.value : null;
    final myName = (p?['full_name'] as String?) ?? '';
    final myAvatar = p?['avatar_url'] as String?;
    final myId = _repo.currentUserId;
    final online = ref.watch(isOnlineProvider);

    final pad = Responsive.horizontalPadding(context);
    final eco = context.eco;

    return Scaffold(
      backgroundColor: eco.background,
      appBar: AppBar(
        title: Text(
          'Explore',
          style: TextStyle(
            fontSize: Responsive.fontSize(context, 24),
            fontWeight: FontWeight.w800,
            color: eco.textPrimary,
          ),
        ),
        centerTitle: false,
        backgroundColor: eco.surface,
        surfaceTintColor: Colors.transparent,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filled(
              tooltip: 'New post',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: _create,
              icon: const Icon(Icons.add),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _feedList(
          myId: myId,
          header: [
            // My Day: you, then the people you follow (only shown here,
            // never in the feed).
            Container(
              color: eco.surface,
              padding: EdgeInsets.fromLTRB(pad, 4, pad, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The feed below is the last saved copy while offline.
                  if (!online) ...[
                    const _OfflineFeedNote(),
                    SizedBox(height: Responsive.size(context, 12)),
                  ],
                  MyDayRow(
                    stories: _stories,
                    following: _following,
                    myId: myId,
                    myName: myName,
                    myAvatar: myAvatar,
                    onAdd: _createMyDay,
                    onOpen: _openStory,
                    onOpenUser: _openFollowedUser,
                  ),
                ],
              ),
            ),

            // Places to go, on the "For you" tab only.
            if (!_followingOnly) ...[
              const SizedBox(height: 8),
              TrendingPlacesSection(key: ValueKey('trending$_refreshKey')),
            ],

            // For you / Following
            const SizedBox(height: 8),
            _FeedTabs(
              followingOnly: _followingOnly,
              onChanged: _setFilter,
            ),

            ..._feedStates(myId),
          ],
        ),
      ),
    );
  }

  /// Loading, error and empty states of the feed (posts come from
  /// [_feedList]).
  List<Widget> _feedStates(String myId) {
    final pad = Responsive.horizontalPadding(context);
    if (_loading) {
      return [
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 12, pad, 8),
          child: const FeedSkeleton(count: 3),
        ),
      ];
    }
    if (_failed) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text(
                'Could not load the feed. Check your connection and try again.',
                textAlign: TextAlign.center,
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      ];
    }
    if (_posts.isEmpty && _followingOnly) {
      return [_FollowingEmpty(
        refreshKey: _refreshKey,
        onFollowChanged: _onSuggestedFollow,
      )];
    }
    if (_posts.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(
                Icons.photo_camera_back_outlined,
                size: 56,
                color: AppColors.mintGreen,
              ),
              const SizedBox(height: 12),
              const Text(
                'No posts yet. Be the first to share a moment!',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: _create,
                child: const Text('Share a moment'),
              ),
            ],
          ),
        ),
      ];
    }
    return const [];
  }

  bool get _showsPosts => !_loading && !_failed && _posts.isNotEmpty;

  /// The whole Explore page as one scroll view: [header] first, then the
  /// posts. A post card is only built when it scrolls into view, so a long
  /// feed stays smooth.
  Widget _feedList({required String myId, required List<Widget> header}) {
    final posts = _showsPosts ? _posts : const <FeedPost>[];
    final footer = _showsPosts && _loadingMore ? 1 : 0;
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      // Sections and posts run edge to edge; each pads its own content.
      padding: EdgeInsets.only(bottom: Responsive.size(context, 24)),
      itemCount: header.length + posts.length + footer,
      itemBuilder: (context, i) {
        if (i < header.length) return header[i];
        final p = i - header.length;
        if (p < posts.length) return _postCard(posts[p], myId);
        return const AppLoadingFooter();
      },
    );
  }

  Widget _postCard(FeedPost post, String myId) => PostCard(
    key: ValueKey(post.id),
    post: post,
    isMine: post.author.id == myId,
    onLike: () => toggleLike(post),
    onComments: () => openComments(post),
    onLikesTap: () => openLikers(post),
    onShare: () => sharePost(post),
    onMenu: (a) => onPostMenu(post, a),
    onAuthorTap: (userId) => context.push('/u/$userId'),
    onPlaceTap: (space) =>
        context.push<void>('/location/${space.id}', extra: space),
    edgeToEdge: true,
  );

  /// Followed someone from the Following tab's suggestions: keep My Day in
  /// step and load their posts into the (until now empty) tab.
  void _onSuggestedFollow(SuggestedUser user) {
    _applyFollowChange(user);
    if (user.following && _followingOnly) unawaited(_load());
  }
}

/// "For you" / "Following" with an underline under the chosen one.
class _FeedTabs extends StatelessWidget {
  const _FeedTabs({required this.followingOnly, required this.onChanged});

  final bool followingOnly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget tab(String label, bool selected, bool value) => Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: () => onChanged(value),
        child: Container(
          padding: const EdgeInsets.fromLTRB(2, 14, 2, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 3,
                color: selected ? AppColors.primaryGreen : Colors.transparent,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? eco.textPrimary : eco.textSecondary,
            ),
          ),
        ),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: eco.surface,
        border: Border(bottom: BorderSide(color: eco.cardBorder)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
      ),
      child: Row(
        children: [
          tab('For you', !followingOnly, false),
          const SizedBox(width: 24),
          tab('Following', followingOnly, true),
        ],
      ),
    );
  }
}

/// The Following tab when it has no posts: a short note, then people to
/// follow (the suggestions used to sit at the top of the whole feed).
class _FollowingEmpty extends StatelessWidget {
  const _FollowingEmpty({
    required this.refreshKey,
    required this.onFollowChanged,
  });

  final int refreshKey;
  final ValueChanged<SuggestedUser> onFollowChanged;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final pad = Responsive.horizontalPadding(context);
    return Container(
      color: eco.surface,
      margin: const EdgeInsets.only(top: 8),
      padding: EdgeInsets.fromLTRB(pad, 24, pad, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: eco.mintLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.eco, color: AppColors.primaryGreen),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'No posts from people you follow yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: eco.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Follow people to see their green space visits here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: eco.textSecondary),
          ),
          const SizedBox(height: 20),
          SuggestedUsersSection(
            key: ValueKey('suggested$refreshKey'),
            title: 'Suggested for you',
            onFollowChanged: onFollowChanged,
          ),
        ],
      ),
    );
  }
}

/// Shown at the top of Explore while offline: what is listed is the last
/// feed that was saved on the phone.
class _OfflineFeedNote extends StatelessWidget {
  const _OfflineFeedNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.eco.orangeLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.streakOrange.withValues(alpha: 0.4),
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_off, size: 18, color: AppColors.streakOrange),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'You are offline. Showing the last posts you saw.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
