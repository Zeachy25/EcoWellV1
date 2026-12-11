import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'post_actions.dart';
import 'post_card.dart';

class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.postId});

  final String postId;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen>
    with PostActions<PostDetailScreen> {
  FeedPost? _post;
  bool _loading = true;
  bool _failed = false;

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final post = await _repo.fetchPost(widget.postId);
      if (!mounted) return;
      setState(() {
        _post = post;
        _loading = false;
      });
    } catch (e) {
      logDebug('Post detail error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  // ---- post actions (see PostActions) ------------------------------------

  @override
  FeedPost? postById(String id) => _post?.id == id ? _post : null;

  @override
  void replacePost(FeedPost post) {
    if (!mounted) return;
    setState(() => _post = post);
  }

  /// The only post here is gone, so leave the page.
  @override
  void removePost(FeedPost post) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.eco.background,
      appBar: AppBar(
        title: const Text('Post'),
        backgroundColor: context.eco.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: PostCardSkeleton(),
      );
    }
    if (_failed || _post == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('This post is no longer available.'),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    final post = _post!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PostCard(
          post: post,
          isMine: post.author.id == _repo.currentUserId,
          onLike: () => toggleLike(post),
          onComments: () => openComments(post),
          onLikesTap: () => openLikers(post),
          onShare: () => sharePost(post),
          onMenu: (a) => onPostMenu(post, a),
          onAuthorTap: (userId) => context.push('/u/$userId'),
          fullCaption: true,
        ),
      ],
    );
  }
}
