import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'community_consent.dart';
import 'liker_update.dart';
import 'post_card.dart';
import 'post_discussion_screen.dart';
import 'post_likers_sheet.dart';
import 'share_sheet.dart';

/// The like / comments / share / delete / report actions of a [PostCard],
/// shared by every screen that shows posts (Explore, a profile, one post).
///
/// A screen only says how it stores its posts: [postById], [replacePost]
/// and [removePost]. Likes update at once and roll back if the server
/// refuses.
mixin PostActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  CommunityRepository get postRepo => ref.read(communityRepositoryProvider);

  /// The screen's current copy of a post, or null when it is gone.
  FeedPost? postById(String id);

  /// Puts an updated copy of a post on screen.
  void replacePost(FeedPost post);

  /// The post was deleted on the server.
  void removePost(FeedPost post);

  /// The post was reposted to the user's feed. Lists reload here.
  void onPostShared() {}

  /// Return false (after telling the user) to block writes, e.g. offline.
  bool canWritePosts() => true;

  void postMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> toggleLike(FeedPost post) async {
    if (!canWritePosts()) return;
    final liked = !post.likedByMe;
    // A like shows your name to others: it needs Consent A (unliking not).
    if (liked && !await ensureCommunityConsent(context, ref)) return;
    if (!mounted) return;
    replacePost(
      post.copyWith(
        likedByMe: liked,
        likeCount: post.likeCount + (liked ? 1 : -1),
        likers: likersAfterToggle(
          ref,
          post.likers,
          liked: liked,
          myId: postRepo.currentUserId,
        ),
      ),
    );
    try {
      await postRepo.setLike(post.id, liked);
    } catch (e) {
      logDebug('Like error: $e');
      if (!mounted) return;
      final current = postById(post.id);
      if (current != null) {
        replacePost(
          current.copyWith(
            likedByMe: !liked,
            likeCount: current.likeCount + (liked ? -1 : 1),
            likers: likersAfterToggle(
              ref,
              current.likers,
              liked: !liked,
              myId: postRepo.currentUserId,
            ),
          ),
        );
      }
      postMessage('Could not update your like.');
    }
  }

  /// Opens the Discussion page. Likes and comment counts changed there
  /// are copied back onto this screen's post as they happen.
  void openComments(FeedPost post) {
    openPostDiscussion(
      context,
      post: postById(post.id) ?? post,
      onPostChanged: (changed) {
        if (!mounted) return;
        final current = postById(post.id);
        if (current == null) return;
        replacePost(
          current.copyWith(
            likeCount: changed.likeCount,
            likedByMe: changed.likedByMe,
            likers: changed.likers,
            commentCount: changed.commentCount,
          ),
        );
      },
    );
  }

  /// "Liked by": everyone who liked the post.
  void openLikers(FeedPost post) {
    showPostLikersSheet(context, post: postById(post.id) ?? post);
  }

  Future<void> sharePost(FeedPost post) async {
    await openShareForPost(
      context,
      post: post,
      repo: postRepo,
      beforeShareToFeed: () => ensureCommunityConsent(context, ref),
      onShared: () {
        postMessage('Shared to your feed.');
        onPostShared();
      },
    );
  }

  Future<void> onPostMenu(FeedPost post, PostMenuAction action) async {
    switch (action) {
      case PostMenuAction.delete:
        await _deletePost(post);
      case PostMenuAction.report:
        await _reportPost(post);
    }
  }

  Future<void> _deletePost(FeedPost post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await postRepo.deletePost(post);
      if (mounted) removePost(post);
    } catch (e) {
      logDebug('Delete post error: $e');
      postMessage('Could not delete the post.');
    }
  }

  Future<void> _reportPost(FeedPost post) async {
    final reason = await showEcoSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Why are you reporting this post?',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final r in reportReasons)
              ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
          ],
        ),
      ),
    );
    if (reason == null) return;
    try {
      await postRepo.reportPost(post.id, reason);
      postMessage('Thanks for letting us know. We will review it.');
    } catch (e) {
      logDebug('Report error: $e');
      postMessage('You already reported this post, or it could not be sent.');
    }
  }
}

/// The choices offered when reporting a post.
const reportReasons = [
  'Inappropriate content',
  'Spam',
  'Privacy concern',
  'Something else',
];
