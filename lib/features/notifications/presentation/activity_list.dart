import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/eco_colors.dart';
import '../data/notifications_controller.dart';
import '../domain/app_notification.dart';
import 'notification_tile.dart';

/// The Activity tab: hearts, comments and follows, "New" then "Earlier".
class ActivityList extends ConsumerWidget {
  const ActivityList({
    super.key,
    required this.onOpen,
    required this.onFollowBack,
  });

  final ValueChanged<NotificationGroup> onOpen;
  final ValueChanged<AppNotification> onFollowBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    final state = ref.watch(notificationsProvider);
    final controller = ref.read(notificationsProvider.notifier);
    final groups = state.groups;
    final fresh = groups.where((g) => g.unread).toList();
    final earlier = groups.where((g) => !g.unread).toList();

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: eco.textSecondary,
        ),
      ),
    );

    Widget tile(NotificationGroup g) => NotificationTile(
      group: g,
      age: notificationAge(g.first.createdAt),
      onTap: () => onOpen(g),
      onFollowBack: () => onFollowBack(g.first),
    );

    final Widget body;
    if (state.loading && groups.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (state.failed && groups.isEmpty) {
      body = _Message(
        icon: Icons.cloud_off_outlined,
        text: 'Could not load your activity.',
        action: 'Try again',
        onAction: controller.refresh,
      );
    } else if (groups.isEmpty) {
      body = const _Message(
        icon: Icons.favorite_border,
        text:
            'When people heart, comment on or follow you, '
            "you'll see it here.",
      );
    } else {
      body = RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView(
          padding: EdgeInsets.only(
            bottom: 16 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          children: [
            if (fresh.isNotEmpty) ...[header('New'), ...fresh.map(tile)],
            if (earlier.isNotEmpty) ...[
              header('Earlier'),
              ...earlier.map(tile),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Activity',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: eco.textPrimary,
                  ),
                ),
              ),
              if (fresh.isNotEmpty)
                TextButton(
                  onPressed: controller.markAllRead,
                  child: const Text('Mark all read'),
                ),
            ],
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: eco.textTertiary),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: eco.textSecondary, height: 1.4),
            ),
            if (action != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}
