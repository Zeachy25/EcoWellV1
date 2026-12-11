import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/theme/status_bar.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/crisis_contacts_card.dart';
import '../../../shared/widgets/full_screen_image_viewer.dart';
import '../../../shared/widgets/offline_note.dart';
import '../../../shared/widgets/underline_tabs.dart';
import '../data/community_repository.dart';
import '../data/follow_live.dart';
import '../data/user_profile_repository.dart';
import '../domain/community_models.dart';
import '../domain/follow_list_entry.dart';
import '../domain/user_profile.dart';
import 'edit_profile_sheet.dart';
import 'post_actions.dart';
import 'post_card.dart';
import 'profile_photo_actions.dart';
import 'user_avatar.dart';

part 'user_profile_widgets.dart';

/// The profile of any EcoWell user: a large cover photo with the profile
/// picture overlapping it, name, "Joined" date, bio, Posts / Followers /
/// Following counts, then Posts and Photos tabs. Your own profile offers
/// Edit profile, a cover-photo button and Need help now; someone else's
/// offers Follow.
class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({
    super.key,
    required this.userId,
    this.name = '',
    this.avatarUrl,
  });

  final String userId;

  /// Optional prefill, so the app bar has a title before the data arrives.
  final String name;
  final String? avatarUrl;

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen>
    with PostActions<UserProfileScreen> {
  List<FeedPost> _posts = [];
  bool _postsLoading = true;
  bool _postsFailed = false;

  /// 0 = Posts, 1 = Photos.
  int _tab = 0;

  /// Optimistic copy shown while a follow request is in flight; it is
  /// dropped as soon as the refreshed profile arrives from the server.
  UserProfile? _followOverride;

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  /// Refreshes the follower / following counts when they change.
  FollowsWatcher? _follows;

  /// This person's active My Day (only for you and people you follow),
  /// shown as a ring around the profile picture.
  MyDayStory? _story;

  late final ProfilePhotoActions _photos = ProfilePhotoActions(
    context,
    ref,
    onChanged: () {
      if (!mounted) return;
      ref.invalidate(userProfileProvider(widget.userId));
      _loadStory();
    },
  );

  Future<void> _loadStory() async {
    try {
      final stories = await _repo.fetchMyDayStories();
      if (!mounted) return;
      MyDayStory? mine;
      for (final s in stories) {
        if (s.userId == widget.userId) mine = s;
      }
      setState(() => _story = mine);
    } catch (e) {
      logDebug('Profile My Day check failed: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _loadPosts();
    _loadStory();
    _follows = FollowsWatcher(widget.userId, () {
      if (mounted) ref.invalidate(userProfileProvider(widget.userId));
    });
  }

  @override
  void dispose() {
    _follows?.close();
    super.dispose();
  }

  void _openFollows(UserProfile p, FollowListKind kind) {
    final tab = kind == FollowListKind.following ? '?tab=following' : '';
    context.push('/u/${p.id}/follows$tab', extra: p.name);
  }

  Future<void> _loadPosts() async {
    setState(() {
      _postsLoading = true;
      _postsFailed = false;
    });
    try {
      final list = await _repo.fetchUserPosts(widget.userId);
      if (!mounted) return;
      setState(() {
        _posts = list;
        _postsLoading = false;
      });
    } catch (e) {
      logDebug('User posts error: $e');
      if (!mounted) return;
      setState(() {
        _postsLoading = false;
        _postsFailed = true;
      });
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(userProfileProvider(widget.userId));
    await _loadPosts();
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
  void onPostShared() => _loadPosts();

  void _openProfile(String userId) {
    if (userId == widget.userId) return;
    context.push('/u/$userId');
  }

  Future<void> _toggleFollow(UserProfile p) async {
    final now = !p.followedByMe;
    setState(
      () => _followOverride = p.copyWith(
        followedByMe: now,
        followerCount: p.followerCount + (now ? 1 : -1),
      ),
    );
    try {
      await _repo.setFollow(p.id, now);
      // The refreshed header becomes the source of truth again. Your own
      // profile changes too (Following count and list).
      ref
        ..invalidate(userProfileProvider(p.id))
        ..invalidate(userProfileProvider(_repo.currentUserId));
    } catch (e) {
      logDebug('Follow error: $e');
      if (!mounted) return;
      setState(() => _followOverride = null);
      postMessage('Could not update. Please try again.');
    }
  }

  Future<void> _editProfile(UserProfile p) async {
    final saved = await showEditProfileSheet(context, profile: p);
    if (saved == true) {
      ref.invalidate(userProfileProvider(p.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(userProfileProvider(widget.userId));
    final online = ref.watch(isOnlineProvider);

    // Drop the optimistic follow copy once a refreshed server answer
    // arrives (kept if the refresh fails, so the button keeps its state).
    ref.listen<AsyncValue<UserProfile?>>(userProfileProvider(widget.userId), (
      _,
      next,
    ) {
      if (_followOverride == null || next is! AsyncData<UserProfile?>) {
        return;
      }
      if (next.value == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _followOverride = null);
      });
    });

    final profile = _followOverride ?? async.value;
    final isMe = widget.userId == _repo.currentUserId;
    final title = profile?.name.isNotEmpty == true
        ? profile!.name
        : (widget.name.isEmpty ? 'Profile' : widget.name);

    if (profile == null && async.isLoading) {
      return _simplePage(title, const ProfileSkeleton());
    }
    if (profile == null && async.hasError) {
      // Your own profile still opens offline from the sign-in details,
      // in the same layout.
      if (isMe) {
        return _profilePage(
          _basicOwnProfile(),
          isMe: true,
          offlineMessage: 'You are offline. Showing basic profile info.',
        );
      }
      return _simplePage(
        title,
        _ProfileMessage(
          icon: Icons.cloud_off,
          text:
              'Could not load this profile. Check your connection '
              'and try again.',
          buttonLabel: 'Try again',
          onPressed: () => ref.invalidate(userProfileProvider(widget.userId)),
        ),
      );
    }
    if (profile == null) {
      return _simplePage(
        'Profile',
        const _ProfileMessage(
          icon: Icons.person_search_outlined,
          text: 'This profile could not be found.',
        ),
      );
    }
    return _profilePage(
      profile,
      isMe: isMe,
      offlineMessage: online
          ? null
          : 'You are offline. Showing the last saved info.',
    );
  }

  /// Loading and error states keep a plain app bar with a back button.
  Widget _simplePage(String title, Widget body) {
    return Scaffold(
      backgroundColor: context.eco.background,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: context.eco.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: body,
    );
  }

  /// Your own profile built from the sign-in details, for when the
  /// profile row cannot load (offline with nothing saved yet).
  UserProfile _basicOwnProfile() {
    final user = Supabase.instance.client.auth.currentUser;
    final meta = user?.userMetadata ?? const {};
    final name = widget.name.isNotEmpty
        ? widget.name
        : ((meta['full_name'] ??
                  meta['name'] ??
                  meta['display_name'] ??
                  user?.email?.split('@').first ??
                  'Profile')
              as String);
    final avatar = widget.avatarUrl ?? (meta['avatar_url'] ?? meta['picture']);
    return UserProfile(
      id: widget.userId,
      name: name,
      avatarUrl: avatar as String?,
      coverUrl: null,
      bio: null,
      joinedAt: user?.createdAt != null
          ? DateTime.tryParse(user!.createdAt)?.toLocal()
          : null,
      followerCount: 0,
      followingCount: 0,
      postCount: 0,
      followedByMe: false,
    );
  }

  Widget _profilePage(
    UserProfile profile, {
    required bool isMe,
    String? offlineMessage,
  }) {
    final pad = Responsive.horizontalPadding(context);
    return Scaffold(
      backgroundColor: context.eco.background,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: Responsive.size(context, 24)),
          children: [
            _ProfileHeader(
              profile: profile,
              isMe: isMe,
              postCount: _posts.isNotEmpty && profile.postCount == 0
                  ? _posts.length
                  : profile.postCount,
              onEdit: () => _editProfile(profile),
              onHelp: () => showCrisisContactsSheet(context),
              onFollow: () => _toggleFollow(profile),
              onFollowers: () =>
                  _openFollows(profile, FollowListKind.followers),
              onFollowing: () =>
                  _openFollows(profile, FollowListKind.following),
              hasMyDay: _story != null && _story!.items.isNotEmpty,
              onAvatar: () =>
                  _photos.avatarTapped(profile, isMe: isMe, story: _story),
              onCover: () => _photos.coverTapped(profile),
              onCoverMenu: () => _photos.coverMenu(profile),
            ),
            if (offlineMessage != null)
              OfflineNote(
                message: offlineMessage,
                margin: EdgeInsets.fromLTRB(pad, 0, pad, 12),
              ),
            UnderlineTabs(
              expand: true,
              tabs: const [
                UnderlineTab('Posts', icon: Icons.chat_bubble_outline),
                UnderlineTab('Photos', icon: Icons.grid_view_rounded),
              ],
              selected: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: 8),
            if (_tab == 0)
              ..._buildPosts(profile, isMe)
            else
              _buildPhotos(profile, isMe),
          ],
        ),
      ),
    );
  }

  // ── Photos tab ─────────────────────────────────────────────────────────

  Widget _buildPhotos(UserProfile profile, bool isMe) {
    if (_postsLoading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: AppProgressIndicator()),
      );
    }
    final urls = [
      for (final post in _posts)
        for (final path in post.photoPaths) CommunityRepository.photoUrl(path),
    ];
    if (urls.isEmpty) {
      return _emptyState(
        isMe
            ? 'Photos from your posts will show here.'
            : '${_firstName(profile)} has not shared any photos yet.',
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 2,
        mainAxisSpacing: 2,
      ),
      itemCount: urls.length,
      itemBuilder: (context, i) => GestureDetector(
        onTap: () => Navigator.of(context, rootNavigator: true).push(
          FullScreenImageViewer.route(
            imageUrls: urls,
            initialIndex: i,
            heroTagPrefix: 'profile_${profile.id}',
          ),
        ),
        child: CachedNetworkImage(
          imageUrl: urls[i],
          fit: BoxFit.cover,
          placeholder: (_, _) => ColoredBox(color: context.eco.surfaceMuted),
          errorWidget: (_, _, _) => ColoredBox(
            color: context.eco.surfaceMuted,
            child: Icon(Icons.image_outlined, color: context.eco.textTertiary),
          ),
        ),
      ),
    );
  }

  String _firstName(UserProfile profile) =>
      profile.name.isEmpty ? 'This person' : profile.name.split(' ').first;

  Widget _emptyState(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      child: Column(
        children: [
          const Icon(
            Icons.photo_camera_back_outlined,
            size: 56,
            color: AppColors.mintGreen,
          ),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.eco.textSecondary),
          ),
        ],
      ),
    );
  }

  // ── Posts tab ──────────────────────────────────────────────────────────

  List<Widget> _buildPosts(UserProfile profile, bool isMe) {
    if (_postsLoading) {
      return [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: Responsive.horizontalPadding(context),
            vertical: 8,
          ),
          child: const FeedSkeleton(count: 2),
        ),
      ];
    }
    if (_postsFailed) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text(
                'Could not load posts. Check your connection and try again.',
                textAlign: TextAlign.center,
              ),
              TextButton(onPressed: _loadPosts, child: const Text('Try again')),
            ],
          ),
        ),
      ];
    }
    if (_posts.isEmpty) {
      return [
        _emptyState(
          isMe
              ? 'You have not shared a moment yet.'
              : '${_firstName(profile)} has not shared any moments yet.',
        ),
      ];
    }
    return [
      for (final post in _posts)
        PostCard(
          key: ValueKey(post.id),
          post: post,
          isMine: post.author.id == _repo.currentUserId,
          onLike: () => toggleLike(post),
          onComments: () => openComments(post),
          onLikesTap: () => openLikers(post),
          onShare: () => sharePost(post),
          onMenu: (a) => onPostMenu(post, a),
          onAuthorTap: _openProfile,
          onPlaceTap: (space) =>
              context.push<void>('/location/${space.id}', extra: space),
          edgeToEdge: true,
        ),
    ];
  }
}
