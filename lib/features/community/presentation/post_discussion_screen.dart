import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/offline/connectivity_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/full_screen_image_viewer.dart';
import '../../home/data/profile_providers.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'community_consent.dart';
import 'liker_update.dart';
import 'post_likers_sheet.dart';
import 'user_avatar.dart';

/// Opens the Discussion page of [post]. [onPostChanged] gets every change
/// made there (the post's like and comment count), so the screen behind it
/// stays in step.
Future<void> openPostDiscussion(
  BuildContext context, {
  required FeedPost post,
  required ValueChanged<FeedPost> onPostChanged,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          PostDiscussionScreen(post: post, onPostChanged: onPostChanged),
    ),
  );
}

/// Strava-style Discussion: the post on top (photo, text, who liked it),
/// then every comment with its own heart, and a comment box at the bottom.
/// The post's author may delete any comment; others only their own.
class PostDiscussionScreen extends ConsumerStatefulWidget {
  const PostDiscussionScreen({
    super.key,
    required this.post,
    required this.onPostChanged,
  });

  final FeedPost post;
  final ValueChanged<FeedPost> onPostChanged;

  @override
  ConsumerState<PostDiscussionScreen> createState() =>
      _PostDiscussionScreenState();
}

class _PostDiscussionScreenState extends ConsumerState<PostDiscussionScreen> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();

  /// The comment being answered (the box at the bottom says so), or null
  /// for a normal top-level comment.
  PostComment? _replyingTo;

  /// Top-level comments whose replies are open.
  final Set<String> _expanded = {};

  late FeedPost _post = widget.post;
  List<PostComment> _comments = [];
  bool _loading = true;
  bool _failed = false;
  bool _sending = false;
  bool _likeBusy = false;
  final Set<String> _commentLikeBusy = {};

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setPost(FeedPost post) {
    setState(() => _post = post);
    widget.onPostChanged(post);
  }

  bool _online() {
    if (ref.read(isOnlineProvider)) return true;
    _message('This needs a connection. You are offline right now.');
    return false;
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- comments ------------------------------------------------------------

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await _repo.fetchComments(_post.id);
      if (!mounted) return;
      setState(() {
        _comments = list;
        _loading = false;
      });
      if (list.length != _post.commentCount) {
        _setPost(_post.copyWith(commentCount: list.length));
      }
    } catch (e) {
      logDebug('Discussion comments error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || !_online()) return;
    if (!await ensureCommunityConsent(context, ref)) return;
    if (!mounted) return;
    setState(() => _sending = true);
    // A reply to a reply hangs under the same top-level comment.
    final target = _replyingTo;
    final parentId = target == null ? null : (target.parentId ?? target.id);
    try {
      await _repo.addComment(_post.id, text, parentId: parentId);
      _input.clear();
      if (parentId != null) {
        _expanded.add(parentId);
        _replyingTo = null;
      }
      await _load();
      if (!mounted) return;
      // Show the new comment (the list is oldest first). A reply opens
      // inside its thread instead.
      if (parentId != null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      logDebug('Add comment error: $e');
      _message('Could not post your comment.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  bool _canDelete(PostComment c) {
    final me = _repo.currentUserId;
    if (me.isEmpty) return false;
    return c.userId == me || _post.author.id == me;
  }

  Future<void> _delete(PostComment c) async {
    if (!_online()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this comment?'),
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
    if (ok != true || !mounted) return;
    try {
      await _repo.deleteComment(c.id);
      if (!mounted) return;
      setState(() {
        // Deleting a comment deletes its replies too.
        _comments = _comments
            .where((x) => x.id != c.id && x.parentId != c.id)
            .toList();
        if (_replyingTo?.id == c.id) _replyingTo = null;
      });
      _setPost(_post.copyWith(commentCount: _comments.length));
    } catch (e) {
      logDebug('Delete comment error: $e');
      _message('Could not delete the comment.');
    }
  }

  /// Starts a reply to [c]. Answering a reply names the person in the box,
  /// like Facebook, since all replies sit under one top-level comment.
  void _startReply(PostComment c) {
    setState(() => _replyingTo = c);
    _input.text = c.isReply ? '@${c.authorName} ' : '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    _inputFocus.requestFocus();
  }

  void _cancelReply() {
    setState(() => _replyingTo = null);
    _input.clear();
    _inputFocus.unfocus();
  }

  void _replaceComment(PostComment c) {
    setState(() {
      _comments = [for (final x in _comments) x.id == c.id ? c : x];
    });
  }

  /// Heart on a comment: shown at once, rolled back if the server refuses.
  Future<void> _toggleCommentLike(PostComment c) async {
    if (_commentLikeBusy.contains(c.id) || !_online()) return;
    final liked = !c.likedByMe;
    _commentLikeBusy.add(c.id);
    _replaceComment(
      c.copyWith(likedByMe: liked, likeCount: c.likeCount + (liked ? 1 : -1)),
    );
    try {
      await _repo.setCommentLike(c.id, liked);
    } catch (e) {
      logDebug('Comment like error: $e');
      if (mounted) {
        _replaceComment(c);
        _message('Could not update your like.');
      }
    } finally {
      _commentLikeBusy.remove(c.id);
    }
  }

  // ---- post like -------------------------------------------------------------

  Future<void> _togglePostLike() async {
    if (_likeBusy || !_online()) return;
    final before = _post;
    final liked = !before.likedByMe;
    if (liked && !await ensureCommunityConsent(context, ref)) return;
    if (!mounted) return;
    _likeBusy = true;
    _setPost(
      before.copyWith(
        likedByMe: liked,
        likeCount: before.likeCount + (liked ? 1 : -1),
        likers: likersAfterToggle(
          ref,
          before.likers,
          liked: liked,
          myId: _repo.currentUserId,
        ),
      ),
    );
    try {
      await _repo.setLike(before.id, liked);
    } catch (e) {
      logDebug('Like error: $e');
      if (mounted) {
        _setPost(
          _post.copyWith(
            likedByMe: before.likedByMe,
            likeCount: before.likeCount,
            likers: before.likers,
          ),
        );
        _message('Could not update your like.');
      }
    } finally {
      _likeBusy = false;
    }
  }

  void _openProfile(String userId) => context.push('/u/$userId');

  void _openPhotos(List<String> urls, int index) {
    Navigator.of(context, rootNavigator: true).push(
      FullScreenImageViewer.route(
        imageUrls: urls,
        initialIndex: index,
        heroTagPrefix: '${_post.id}_discussion',
      ),
    );
  }

  // ---- build -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final profile = ref.watch(profileProvider);
    final me = profile.hasValue ? profile.value : null;

    return Scaffold(
      backgroundColor: eco.surface,
      appBar: AppBar(
        title: const Text('Discussion'),
        centerTitle: true,
        backgroundColor: eco.surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: eco.textPrimary,
        shape: Border(bottom: BorderSide(color: eco.cardBorder)),
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  _header(context),
                  ..._commentRows(context),
                ],
              ),
            ),
          ),
          _inputBar(
            context,
            myName: (me?['full_name'] as String?) ?? '',
            myAvatar: me?['avatar_url'] as String?,
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final eco = context.eco;
    final p = _post;
    final urls = [
      for (final path in p.photoPaths) CommunityRepository.photoUrl(path),
    ];
    final caption = p.caption?.trim() ?? '';
    final meta = [
      p.author.name,
      timeAgo(p.createdAt),
      if (p.placeName.trim().isNotEmpty) p.placeName,
      if (p.visitMinutes != null)
        '${formatDuration(p.visitMinutes! * 60.0)} visit',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (urls.isNotEmpty)
          GestureDetector(
            onTap: () => _openPhotos(urls, 0),
            child: SizedBox(
              height: 180,
              width: double.infinity,
              child: CachedNetworkImage(
                imageUrl: urls.first,
                fit: BoxFit.cover,
                placeholder: (_, _) => ColoredBox(color: eco.surfaceMuted),
                errorWidget: (_, _, _) => ColoredBox(
                  color: eco.surfaceMuted,
                  child: Icon(Icons.image_outlined, color: eco.textTertiary),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                caption.isNotEmpty
                    ? caption
                    : (p.placeName.trim().isNotEmpty ? p.placeName : 'Post'),
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                  color: eco.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => _openProfile(p.author.id),
                child: Text(
                  meta,
                  style: TextStyle(fontSize: 13, color: eco.textSecondary),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: p.likedByMe ? 'Unlike' : 'Like',
                onPressed: _togglePostLike,
                icon: Icon(
                  p.likedByMe ? Icons.favorite : Icons.favorite_border,
                  size: 28,
                  color: p.likedByMe ? AppColors.primaryGreen : eco.greenInk,
                ),
              ),
              Expanded(
                child: Semantics(
                  button: p.likeCount > 0,
                  label: 'Show who liked this',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: p.likeCount > 0
                        ? () => showPostLikersSheet(context, post: p)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Text(
                            formatCount(p.likeCount),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: eco.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          for (var i = 0; i < p.likers.length && i < 3; i++)
                            Align(
                              widthFactor: 0.75,
                              child: CircleAvatar(
                                radius: 16,
                                backgroundColor: eco.surface,
                                child: UserAvatar(
                                  name: p.likers[i].name,
                                  url: p.likers[i].avatarUrl,
                                  radius: 14,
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
        Divider(height: 1, color: eco.cardBorder),
      ],
    );
  }

  List<Widget> _commentRows(BuildContext context) {
    final eco = context.eco;
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: CommentsSkeleton(),
        ),
      ];
    }
    if (_failed) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text('Could not load comments.'),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      ];
    }
    if (_comments.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
          child: Column(
            children: [
              Icon(Icons.forum_outlined, size: 40, color: eco.textTertiary),
              const SizedBox(height: 8),
              Text(
                'No comments yet. Say something kind!',
                textAlign: TextAlign.center,
                style: TextStyle(color: eco.textSecondary),
              ),
            ],
          ),
        ),
      ];
    }
    // Top-level comments in order, each followed by its replies. A reply
    // whose parent is gone shows as a normal comment.
    final ids = {for (final c in _comments) c.id};
    final replies = <String, List<PostComment>>{};
    final tops = <PostComment>[];
    for (final c in _comments) {
      final parent = c.parentId;
      if (parent != null && ids.contains(parent)) {
        (replies[parent] ??= []).add(c);
      } else {
        tops.add(c);
      }
    }

    Widget tile(PostComment c, {bool isReply = false}) => _CommentTile(
      comment: c,
      isReply: isReply,
      canDelete: _canDelete(c),
      onOpenProfile: _openProfile,
      onLike: () => _toggleCommentLike(c),
      onReply: () => _startReply(c),
      onDelete: () => _delete(c),
    );

    return [
      for (final c in tops) ...[
        tile(c),
        if (replies[c.id] case final list? when list.isNotEmpty)
          if (_expanded.contains(c.id)) ...[
            for (final r in list) tile(r, isReply: true),
            _RepliesToggle(
              label: 'Hide replies',
              onTap: () => setState(() => _expanded.remove(c.id)),
            ),
          ] else
            _RepliesToggle(
              label:
                  'View ${list.length} ${list.length == 1 ? 'reply' : 'replies'}',
              onTap: () => setState(() => _expanded.add(c.id)),
            ),
      ],
    ];
  }

  Widget _inputBar(
    BuildContext context, {
    required String myName,
    required String? myAvatar,
  }) {
    final eco = context.eco;
    final replying = _replyingTo;
    return Container(
      decoration: BoxDecoration(
        color: eco.surface,
        border: Border(top: BorderSide(color: eco.cardBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (replying != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Replying to ${replying.authorName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: eco.textSecondary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancel reply',
                      visualDensity: VisualDensity.compact,
                      onPressed: _cancelReply,
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: eco.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              UserAvatar(name: myName, url: myAvatar, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _input,
                  focusNode: _inputFocus,
                  maxLength: 500,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: replying == null
                        ? 'Add a comment'
                        : 'Write a reply',
                    counterText: '',
                    isDense: true,
                    filled: true,
                    fillColor: eco.surfaceMuted,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: const BorderSide(
                        color: AppColors.primaryGreen,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _sending
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton(
                      onPressed: _send,
                      child: const Text(
                        'Send',
                        style: TextStyle(fontWeight: FontWeight.w700),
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

/// "View 3 replies" / "Hide replies" under a comment.
class _RepliesToggle extends StatelessWidget {
  const _RepliesToggle({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: eco.cardBorder)),
      ),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: 68),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 40),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: eco.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.canDelete,
    required this.onOpenProfile,
    required this.onLike,
    required this.onReply,
    required this.onDelete,
    this.isReply = false,
  });

  final PostComment comment;
  final bool canDelete;
  final bool isReply;
  final ValueChanged<String> onOpenProfile;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final c = comment;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: eco.cardBorder)),
      ),
      padding: EdgeInsets.fromLTRB(isReply ? 56 : 16, 14, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => onOpenProfile(c.userId),
            child: UserAvatar(
              name: c.authorName,
              url: c.authorAvatar,
              radius: isReply ? 15 : 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => onOpenProfile(c.userId),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: c.authorName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: eco.textPrimary,
                          ),
                        ),
                        TextSpan(text: ' · ${timeAgo(c.createdAt)}'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: eco.textSecondary),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  c.body,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: eco.textPrimary,
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      tooltip: c.likedByMe ? 'Unlike comment' : 'Like comment',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      onPressed: onLike,
                      icon: Icon(
                        c.likedByMe ? Icons.favorite : Icons.favorite_border,
                        size: 20,
                        color: c.likedByMe
                            ? AppColors.primaryGreen
                            : eco.textSecondary,
                      ),
                    ),
                    if (c.likeCount > 0)
                      Text(
                        '${c.likeCount} ${c.likeCount == 1 ? 'like' : 'likes'}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: eco.textSecondary,
                        ),
                      ),
                    TextButton(
                      onPressed: onReply,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: Text(
                        'Reply',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: eco.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (canDelete)
            IconButton(
              tooltip: 'Delete comment',
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: eco.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
