import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'user_avatar.dart';

/// Opens the comments of a post. [onCountChanged] gets the new total.
/// The post's author may delete any comment on it.
Future<void> showCommentsSheet(
  BuildContext context, {
  required FeedPost post,
  required ValueChanged<int> onCountChanged,
}) {
  return _showSheet(
    context,
    onCountChanged: onCountChanged,
    sourceFor: (repo) => CommentsSource(
      what: 'comment',
      load: () => repo.fetchComments(post.id),
      add: (text) => repo.addComment(post.id, text),
      delete: repo.deleteComment,
      moderatorId: post.author.id,
    ),
  );
}

/// Opens the comments of a green space. [onCountChanged] gets the new total.
Future<void> showPlaceCommentsSheet(
  BuildContext context, {
  required String placeId,
  required ValueChanged<int> onCountChanged,
}) {
  return _showSheet(
    context,
    onCountChanged: onCountChanged,
    sourceFor: (repo) => CommentsSource(
      what: 'place comment',
      load: () => repo.fetchPlaceComments(placeId),
      add: (text) => repo.addPlaceComment(placeId, text),
      delete: repo.deletePlaceComment,
    ),
  );
}

/// Where one comments sheet reads and writes its comments.
class CommentsSource {
  const CommentsSource({
    required this.what,
    required this.load,
    required this.add,
    required this.delete,
    this.moderatorId,
  });

  /// For log lines, e.g. "place comment".
  final String what;
  final Future<List<CommentData>> Function() load;
  final Future<void> Function(String text) add;
  final Future<void> Function(String commentId) delete;

  /// A user who may delete every comment (the post's author), besides each
  /// comment's own writer.
  final String? moderatorId;
}

Future<void> _showSheet(
  BuildContext context, {
  required CommentsSource Function(CommunityRepository repo) sourceFor,
  required ValueChanged<int> onCountChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) =>
        _CommentsSheet(sourceFor: sourceFor, onCountChanged: onCountChanged),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.sourceFor, required this.onCountChanged});

  final CommentsSource Function(CommunityRepository repo) sourceFor;
  final ValueChanged<int> onCountChanged;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final _input = TextEditingController();
  List<CommentData> _comments = [];
  bool _loading = true;
  bool _failed = false;
  bool _sending = false;

  late final CommunityRepository _repo = ref.read(communityRepositoryProvider);
  late final CommentsSource _source = widget.sourceFor(_repo);

  bool _canDelete(CommentData c) {
    final me = _repo.currentUserId;
    if (me.isEmpty) return false;
    return c.userId == me || _source.moderatorId == me;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await _source.load();
      if (!mounted) return;
      setState(() {
        _comments = list;
        _loading = false;
      });
    } catch (e) {
      logDebug('Load ${_source.what}s error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _source.add(text);
      _input.clear();
      await _load();
      widget.onCountChanged(_comments.length);
    } catch (e) {
      logDebug('Add ${_source.what} error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not post your comment.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(CommentData c) async {
    try {
      await _source.delete(c.id);
      if (!mounted) return;
      setState(() => _comments = _comments.where((x) => x.id != c.id).toList());
      widget.onCountChanged(_comments.length);
    } catch (e) {
      logDebug('Delete ${_source.what} error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete the comment.')),
        );
      }
    }
  }

  /// Tap on a commenter: close this sheet, then open their profile.
  void _openProfile(String userId) {
    final navigator = Navigator.of(context);
    final router = GoRouter.of(context);
    navigator.pop();
    router.push('/u/$userId');
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final height = MediaQuery.sizeOf(context).height * 0.7;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Text(
              'Comments',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const Divider(),
            Expanded(child: _buildList()),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Add a comment...',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send',
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send, color: AppColors.streakOrange),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_loading) {
      return const SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: CommentsSkeleton(),
      );
    }
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load comments.'),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (_comments.isEmpty) {
      return const Center(child: Text('No comments yet. Say something kind!'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: _comments.length,
      itemBuilder: (context, i) => _CommentRow(
        comment: _comments[i],
        canDelete: _canDelete(_comments[i]),
        onOpenProfile: _openProfile,
        onDelete: _delete,
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({
    required this.comment,
    required this.canDelete,
    required this.onOpenProfile,
    required this.onDelete,
  });

  final CommentData comment;
  final bool canDelete;
  final ValueChanged<String> onOpenProfile;
  final ValueChanged<CommentData> onDelete;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => onOpenProfile(c.userId),
            child: UserAvatar(
              name: c.authorName,
              url: c.authorAvatar,
              radius: 16,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onTap: () => onOpenProfile(c.userId),
                        child: Text(
                          c.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      timeAgo(c.createdAt),
                      style: TextStyle(
                        fontSize: 11,
                        color: context.eco.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(c.body),
              ],
            ),
          ),
          if (canDelete)
            IconButton(
              tooltip: 'Delete',
              visualDensity: VisualDensity.compact,
              onPressed: () => onDelete(c),
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: context.eco.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
