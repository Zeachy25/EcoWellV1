import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../data/community_repository.dart';
import '../data/follow_live.dart';
import '../data/user_profile_repository.dart';
import '../domain/follow_list_entry.dart';
import '../domain/user_profile.dart';
import 'user_avatar.dart';

/// Followers and Following of one user, as two tabs with a search box.
/// Opened by tapping the counts on a profile.
class FollowListScreen extends ConsumerStatefulWidget {
  const FollowListScreen({
    super.key,
    required this.userId,
    this.name = '',
    this.initial = FollowListKind.followers,
  });

  final String userId;

  /// The profile's name, shown in the app bar.
  final String name;
  final FollowListKind initial;

  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initial == FollowListKind.followers ? 0 : 1,
  );
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  FollowsWatcher? _follows;

  @override
  void initState() {
    super.initState();
    // Someone followed or unfollowed: refresh the counts, which also
    // reloads the lists below (see _FollowTabState).
    _follows = FollowsWatcher(widget.userId, () {
      if (mounted) ref.invalidate(userProfileProvider(widget.userId));
    });
  }

  @override
  void dispose() {
    _follows?.close();
    _debounce?.cancel();
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = text.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final profile = ref.watch(userProfileProvider(widget.userId)).value;
    final name = profile?.name.isNotEmpty == true ? profile!.name : widget.name;

    String tabLabel(int? count, String label) =>
        count == null ? label : '$count $label';

    return Scaffold(
      backgroundColor: eco.surface,
      appBar: AppBar(
        backgroundColor: eco.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(name.isEmpty ? 'Followers' : name),
        bottom: TabBar(
          controller: _tabs,
          labelStyle: const TextStyle(fontWeight: FontWeight.w800),
          tabs: [
            Tab(text: tabLabel(profile?.followerCount, 'Followers')),
            Tab(text: tabLabel(profile?.followingCount, 'Following')),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _search,
              onChanged: _onSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _FollowTab(
                  key: ValueKey('followers|$_query'),
                  userId: widget.userId,
                  kind: FollowListKind.followers,
                  query: _query,
                ),
                _FollowTab(
                  key: ValueKey('following|$_query'),
                  userId: widget.userId,
                  kind: FollowListKind.following,
                  query: _query,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowTab extends ConsumerStatefulWidget {
  const _FollowTab({
    super.key,
    required this.userId,
    required this.kind,
    required this.query,
  });

  final String userId;
  final FollowListKind kind;
  final String query;

  @override
  ConsumerState<_FollowTab> createState() => _FollowTabState();
}

class _FollowTabState extends ConsumerState<_FollowTab>
    with AutomaticKeepAliveClientMixin {
  List<FollowListEntry> _people = [];
  bool _loading = true;
  bool _failed = false;

  /// This tab's count the last time the profile loaded. When it changes
  /// (an unfollow on someone's profile, a new follower), the list reloads.
  int? _lastCount;

  /// Rows whose Follow button is busy.
  final Set<String> _busy = {};

  UserProfileRepository get _repo => ref.read(userProfileRepositoryProvider);
  String get _me => _repo.currentUserId;
  bool get _ownFollowers =>
      widget.userId == _me && widget.kind == FollowListKind.followers;
  bool get _ownFollowing =>
      widget.userId == _me && widget.kind == FollowListKind.following;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastCount = _countOf(ref.read(userProfileProvider(widget.userId)).value);
    _load();
  }

  int? _countOf(UserProfile? p) {
    if (p == null) return null;
    return widget.kind == FollowListKind.followers
        ? p.followerCount
        : p.followingCount;
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final list = await _repo.fetchFollowList(
        widget.userId,
        widget.kind,
        search: widget.query,
      );
      if (!mounted) return;
      setState(() {
        _people = list;
        _loading = false;
        _failed = false;
      });
    } catch (e) {
      logDebug('Follow list error: $e');
      if (!mounted) return;
      // A quiet refresh that fails keeps the list that is on screen.
      if (silent) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggleFollow(FollowListEntry person) async {
    if (_busy.contains(person.id)) return;
    final now = !person.iFollow;
    // On your own Following list an unfollowed person leaves the list.
    final leavesList = !now && _ownFollowing;
    final before = _people;
    setState(() {
      _busy.add(person.id);
      if (leavesList) {
        _people = _people.where((p) => p.id != person.id).toList();
      } else {
        _replace(person.copyWith(iFollow: now));
      }
    });
    try {
      await ref.read(communityRepositoryProvider).setFollow(person.id, now);
      // The profiles' counts change too.
      ref
        ..invalidate(userProfileProvider(person.id))
        ..invalidate(userProfileProvider(widget.userId))
        ..invalidate(userProfileProvider(_me));
    } catch (e) {
      logDebug('Follow from list error: $e');
      if (!mounted) return;
      setState(() {
        if (leavesList) {
          _people = before;
        } else {
          _replace(person);
        }
      });
      _message(friendlyError(e, action: now ? 'follow' : 'unfollow'));
    } finally {
      if (mounted) setState(() => _busy.remove(person.id));
    }
  }

  void _replace(FollowListEntry person) {
    _people = [for (final p in _people) p.id == person.id ? person : p];
  }

  Future<void> _showFollowerMenu(FollowListEntry person) async {
    final choice = await showEcoSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: UserAvatar(name: person.name, url: person.avatarUrl),
              title: Text(
                person.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Follows you'),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('View profile'),
              onTap: () => Navigator.pop(context, 'view'),
            ),
            ListTile(
              leading: Icon(
                Icons.person_remove_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Remove follower',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              subtitle: const Text("They won't be told."),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'view') unawaited(context.push('/u/${person.id}'));
    if (choice == 'remove') await _remove(person);
  }

  Future<void> _remove(FollowListEntry person) async {
    final before = _people;
    setState(() => _people = _people.where((p) => p.id != person.id).toList());
    try {
      await _repo.removeFollower(person.id);
      ref.invalidate(userProfileProvider(widget.userId));
    } catch (e) {
      logDebug('Remove follower error: $e');
      if (!mounted) return;
      setState(() => _people = before);
      _message(friendlyError(e, action: 'remove this follower'));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final eco = context.eco;

    // Reload quietly when this tab's count changes elsewhere.
    ref.listen<AsyncValue<UserProfile?>>(userProfileProvider(widget.userId), (
      _,
      next,
    ) {
      final count = _countOf(next.value);
      if (count == null) return;
      final changed = _lastCount != null && _lastCount != count;
      _lastCount = count;
      if (changed && !_loading) _load(silent: true);
    });

    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load this list.',
                style: TextStyle(color: eco.textSecondary),
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                onPressed: _load,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: _people.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: Responsive.size(context, 80)),
                Icon(Icons.group_outlined, size: 48, color: eco.textTertiary),
                const SizedBox(height: 12),
                Text(
                  widget.query.isNotEmpty
                      ? 'No one matches "${widget.query}".'
                      : widget.kind == FollowListKind.followers
                      ? 'No followers yet.'
                      : 'Not following anyone yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: eco.textSecondary),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: 4,
                bottom: 16 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              itemCount: _people.length,
              itemBuilder: (context, i) => _row(_people[i]),
            ),
    );
  }

  Widget _row(FollowListEntry person) {
    final eco = context.eco;
    final isMe = person.id == _me;

    Widget? action;
    if (!isMe) {
      final label = person.iFollow
          ? 'Following'
          : person.followsMe
          ? 'Follow back'
          : 'Follow';
      final busy = _busy.contains(person.id);
      // Normal size: the app theme makes filled buttons full width.
      action = person.iFollow
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(96, 38)),
              onPressed: busy ? null : () => _toggleFollow(person),
              child: Text(label),
            )
          : FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 38)),
              onPressed: busy ? null : () => _toggleFollow(person),
              child: Text(label),
            );
    }

    return InkWell(
      onTap: () => context.push('/u/${person.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            UserAvatar(name: person.name, url: person.avatarUrl, radius: 23),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMe ? '${person.name} (You)' : person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Responsive.fontSize(context, 15),
                      fontWeight: FontWeight.w800,
                      color: eco.textPrimary,
                    ),
                  ),
                  if (person.followsMe && !isMe)
                    Text(
                      'Follows you',
                      style: TextStyle(
                        fontSize: Responsive.fontSize(context, 12.5),
                        fontWeight: FontWeight.w700,
                        color: eco.accent,
                      ),
                    ),
                ],
              ),
            ),
            ?action,
            if (_ownFollowers)
              IconButton(
                tooltip: 'More',
                icon: const Icon(Icons.more_horiz),
                onPressed: () => _showFollowerMenu(person),
              ),
          ],
        ),
      ),
    );
  }
}
