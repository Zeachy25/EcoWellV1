import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/status_bar.dart';
import '../../../core/utils/format.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import 'user_avatar.dart';

/// Full-screen My Day viewer.
///
/// Tap right/left for next/previous photo, hold to pause, swipe sideways to
/// switch person, swipe down (or X) to close. Your own My Days show a view
/// count and a delete button.
class MyDayViewer extends ConsumerStatefulWidget {
  const MyDayViewer({super.key, required this.stories, this.initialIndex = 0});

  final List<MyDayStory> stories;
  final int initialIndex;

  @override
  ConsumerState<MyDayViewer> createState() => _MyDayViewerState();
}

class _MyDayViewerState extends ConsumerState<MyDayViewer> {
  late final PageController _pager = PageController(
    initialPage: widget.initialIndex,
  );
  late int _current = widget.initialIndex;

  CommunityRepository get _repo => ref.read(communityRepositoryProvider);

  /// My Days you hearted, and the heart count of your own.
  Set<String> _hearted = {};
  Map<String, int> _heartCounts = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadHearts());
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _loadHearts() async {
    final ids = [
      for (final s in widget.stories)
        for (final i in s.items) i.id,
    ];
    try {
      final r = await _repo.fetchMyDayHearts(ids);
      if (!mounted) return;
      setState(() {
        _hearted = r.mine;
        _heartCounts = r.counts;
      });
    } catch (e) {
      logDebug('My Day hearts not loaded: $e');
    }
  }

  Future<void> _toggleHeart(MyDayItem item) async {
    final on = !_hearted.contains(item.id);
    setState(() => on ? _hearted.add(item.id) : _hearted.remove(item.id));
    try {
      await _repo.setMyDayHeart(item.id, on);
    } catch (e) {
      logDebug('My Day heart error: $e');
      if (!mounted) return;
      setState(() => on ? _hearted.remove(item.id) : _hearted.add(item.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(e, action: on ? 'send your heart' : 'remove it'),
          ),
        ),
      );
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  void _nextStory() {
    if (_current < widget.stories.length - 1) {
      _pager.nextPage(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    } else {
      _close();
    }
  }

  /// Returns false when there is no previous person.
  bool _prevStory() {
    if (_current == 0) return false;
    _pager.previousPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
    return true;
  }

  Future<void> _seen(MyDayItem item) async {
    if (item.viewedByMe || item.userId == _repo.currentUserId) return;
    try {
      await _repo.markMyDayViewed(item.id);
    } catch (e) {
      logDebug('Mark viewed error: $e');
    }
  }

  Future<void> _delete(MyDayItem item) async {
    try {
      await _repo.deleteMyDay(item);
      _close();
    } catch (e) {
      logDebug('Delete My Day error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete this My Day.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      darkBackground: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: PageView.builder(
          controller: _pager,
          itemCount: widget.stories.length,
          onPageChanged: (i) => setState(() => _current = i),
          itemBuilder: (_, i) {
            final story = widget.stories[i];
            return _StoryPage(
              key: ValueKey(story.userId),
              story: story,
              active: i == _current,
              isMine: story.userId == _repo.currentUserId,
              onSeen: _seen,
              onDelete: _delete,
              hearted: _hearted,
              heartCounts: _heartCounts,
              onHeart: _toggleHeart,
              onNextStory: _nextStory,
              onPrevStory: _prevStory,
              onClose: _close,
            );
          },
        ),
      ),
    );
  }
}

class _StoryPage extends StatefulWidget {
  const _StoryPage({
    super.key,
    required this.story,
    required this.active,
    required this.isMine,
    required this.onSeen,
    required this.onDelete,
    required this.hearted,
    required this.heartCounts,
    required this.onHeart,
    required this.onNextStory,
    required this.onPrevStory,
    required this.onClose,
  });

  final MyDayStory story;
  final bool active;
  final bool isMine;
  final ValueChanged<MyDayItem> onSeen;
  final Future<void> Function(MyDayItem) onDelete;
  final Set<String> hearted;
  final Map<String, int> heartCounts;
  final ValueChanged<MyDayItem> onHeart;
  final VoidCallback onNextStory;
  final bool Function() onPrevStory;
  final VoidCallback onClose;

  @override
  State<_StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<_StoryPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });

  int _i = 0;
  bool _ready = false; // current photo is on screen
  bool _holding = false;

  MyDayItem get _item => widget.story.items[_i];

  /// Tap on the author: close the viewer, then open their profile.
  void _openAuthorProfile() {
    final router = GoRouter.of(context);
    widget.onClose();
    router.push('/u/${widget.story.userId}');
  }

  @override
  void initState() {
    super.initState();
    // Start at the first photo you have not watched yet.
    final firstUnseen = widget.story.items.indexWhere((e) => !e.viewedByMe);
    _i = (widget.isMine || firstUnseen < 0) ? 0 : firstUnseen;
  }

  @override
  void didUpdateWidget(covariant _StoryPage old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      if (widget.active) {
        if (_ready) _start();
      } else {
        _ctrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _start() {
    _ctrl.forward(from: 0);
    widget.onSeen(_item);
  }

  void _onReady() {
    if (!mounted || _ready) return;
    _ready = true;
    if (widget.active && !_holding) _start();
  }

  void _goTo(int index) {
    setState(() {
      _i = index;
      _ready = false;
      _ctrl.value = 0;
    });
  }

  void _next() {
    if (_i < widget.story.items.length - 1) {
      _goTo(_i + 1);
    } else {
      widget.onNextStory();
    }
  }

  void _prev() {
    if (_i > 0) {
      _goTo(_i - 1);
    } else if (!widget.onPrevStory()) {
      _ctrl.forward(from: 0); // first photo of the first person: restart
    }
  }

  Future<void> _confirmDelete() async {
    _ctrl.stop();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this My Day?'),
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
    if (ok == true) {
      await widget.onDelete(_item);
    }
    if (mounted && ok != true && _ready) unawaited(_ctrl.forward());
  }

  String? _visitText(MyDayItem item) {
    final parts = <String>[];
    if (item.visitMinutes != null) {
      parts.add(formatDuration(item.visitMinutes! * 60.0));
    }
    final r = item.stressReduction;
    if (r != null) {
      parts.add(
        r > 0
            ? 'Stress score down $r'
            : (r < 0 ? 'Stress score up ${-r}' : 'Stress score unchanged'),
      );
    }
    return parts.isEmpty ? null : parts.join(' \u00b7 ');
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final story = widget.story;
    final visit = _visitText(item);
    final hasCaption = item.caption != null && item.caption!.isNotEmpty;
    final hearts = widget.heartCounts[item.id] ?? 0;
    final hearted = widget.hearted.contains(item.id);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final w = MediaQuery.sizeOf(context).width;
        d.localPosition.dx < w / 3 ? _prev() : _next();
      },
      onLongPressStart: (_) {
        _holding = true;
        _ctrl.stop();
      },
      onLongPressEnd: (_) {
        _holding = false;
        if (_ready && widget.active) _ctrl.forward();
      },
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) widget.onClose();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Photo (cached, so a story still shows without a connection)
          CachedNetworkImage(
            imageUrl: CommunityRepository.photoUrl(item.photoPath),
            key: ValueKey(item.id),
            imageBuilder: (context, imageProvider) => Image(
              image: imageProvider,
              fit: BoxFit.cover,
              frameBuilder: (_, child, frame, _) {
                if (frame != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _onReady(),
                  );
                }
                return child;
              },
            ),
            placeholder: (_, _) => const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
            errorWidget: (_, _, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _onReady());
              return const Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 56,
                ),
              );
            },
          ),

          // Top shade
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Progress bars + header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Row(
                      children: [
                        for (var n = 0; n < story.items.length; n++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: AnimatedBuilder(
                                  animation: _ctrl,
                                  builder: (_, _) => LinearProgressIndicator(
                                    minHeight: 3,
                                    value: n < _i
                                        ? 1
                                        : (n == _i ? _ctrl.value : 0),
                                    backgroundColor: Colors.white24,
                                    valueColor: const AlwaysStoppedAnimation(
                                      Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: widget.isMine ? null : _openAuthorProfile,
                          child: UserAvatar(
                            name: story.name,
                            url: story.avatarUrl,
                            radius: 17,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: GestureDetector(
                                  onTap: widget.isMine
                                      ? null
                                      : _openAuthorProfile,
                                  child: Text(
                                    widget.isMine ? 'Your day' : story.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                timeAgo(item.createdAt),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.isMine)
                          IconButton(
                            tooltip: 'Delete',
                            onPressed: _confirmDelete,
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.white,
                            ),
                          ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: widget.onClose,
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom: place, visit stats, caption, views
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  56,
                  widget.isMine ? 16 : 76,
                  0,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.7),
                    ],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _GlassChip(
                              icon: Icons.location_on,
                              text: item.placeName,
                            ),
                            if (visit != null)
                              _GlassChip(
                                icon: Icons.self_improvement,
                                text: visit,
                              ),
                          ],
                        ),
                        if (hasCaption)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              item.caption!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                height: 1.35,
                              ),
                            ),
                          ),
                        if (widget.isMine)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.visibility_outlined,
                                  size: 16,
                                  color: Colors.white70,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${formatCount(item.viewCount)} '
                                  '${item.viewCount == 1 ? 'view' : 'views'}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                                if (hearts > 0) ...[
                                  const SizedBox(width: 14),
                                  const Icon(
                                    Icons.favorite,
                                    size: 15,
                                    color: Color(0xFFE0566F),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${formatCount(hearts)} '
                                    '${hearts == 1 ? 'heart' : 'hearts'}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Heart (other people's My Day)
          if (!widget.isMine)
            Positioned(
              right: 14,
              bottom: 16 + MediaQuery.viewPaddingOf(context).bottom,
              child: Material(
                color: Colors.white.withValues(alpha: 0.15),
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: hearted ? 'Remove heart' : 'Heart this My Day',
                  iconSize: 28,
                  padding: const EdgeInsets.all(10),
                  onPressed: () => widget.onHeart(item),
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: Tween(begin: 0.6, end: 1.0).animate(
                        CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                      ),
                      child: child,
                    ),
                    child: Icon(
                      hearted ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(hearted),
                      color: hearted ? const Color(0xFFE0566F) : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
