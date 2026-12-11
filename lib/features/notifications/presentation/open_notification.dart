import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../community/data/community_repository.dart';
import '../../community/presentation/my_day_viewer.dart';
import '../data/notifications_controller.dart';
import '../domain/app_notification.dart';

/// Marks [group] read and opens what it is about: the post, your My Day
/// (if it is still up) or the person's profile.
///
/// [context] must stay mounted (use the screen, not a sheet that closes).
Future<void> openNotification(
  BuildContext context,
  WidgetRef ref,
  NotificationGroup group,
) async {
  unawaited(ref.read(notificationsProvider.notifier).markRead(group.ids));
  final n = group.first;
  final router = GoRouter.of(context);
  switch (n.kind) {
    case NotificationKind.postLike:
    case NotificationKind.postComment:
    case NotificationKind.commentLike:
      if (n.postId != null) await router.push<void>('/post/${n.postId}');
    case NotificationKind.follow:
      await router.push<void>('/u/${n.actorId}');
    case NotificationKind.myDayLike:
      await _openMyDay(context, ref, n.myDayId);
  }
}

Future<void> _openMyDay(
  BuildContext context,
  WidgetRef ref,
  String? myDayId,
) async {
  final repo = ref.read(communityRepositoryProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    final stories = await repo.fetchMyDayStories();
    final mine = stories
        .where((s) => s.userId == repo.currentUserId)
        .where((s) => s.items.any((i) => i.id == myDayId))
        .toList();
    if (mine.isEmpty) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('That My Day has ended.')),
      );
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MyDayViewer(stories: mine),
      ),
    );
  } catch (e) {
    logDebug('Open My Day from notification error: $e');
    messenger?.showSnackBar(
      SnackBar(content: Text(friendlyError(e, action: 'open your My Day'))),
    );
  }
}

/// Follow back from a follow notification.
Future<void> followBack(
  BuildContext context,
  WidgetRef ref,
  AppNotification n,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final controller = ref.read(notificationsProvider.notifier);
  controller.followedBack(n.actorId);
  unawaited(controller.markRead([n.id]));
  try {
    await ref.read(communityRepositoryProvider).setFollow(n.actorId, true);
  } catch (e) {
    logDebug('Follow back error: $e');
    unawaited(controller.refresh());
    messenger?.showSnackBar(
      SnackBar(content: Text(friendlyError(e, action: 'follow back'))),
    );
  }
}
