import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/eco_colors.dart';
import '../../community/data/community_repository.dart';
import '../../community/presentation/user_avatar.dart';
import '../domain/app_notification.dart';

const _heartRed = Color(0xFFE0566F);
const _commentBlue = Color(0xFF3D7EF0);

/// Small coloured icon on the avatar: heart, speech bubble or person.
({IconData icon, Color color}) notificationBadge(NotificationKind kind) =>
    switch (kind) {
      NotificationKind.postLike ||
      NotificationKind.myDayLike ||
      NotificationKind.commentLike => (icon: Icons.favorite, color: _heartRed),
      NotificationKind.postComment => (
        icon: Icons.chat_bubble,
        color: _commentBlue,
      ),
      NotificationKind.follow => (
        icon: Icons.person_add_alt_1,
        color: const Color(0xFF227B4E),
      ),
    };

/// Avatar with the kind badge in the corner.
class NotificationAvatar extends StatelessWidget {
  const NotificationAvatar({super.key, required this.group, this.radius = 24});

  final NotificationGroup group;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final badge = notificationBadge(group.first.kind);
    final size = radius * 0.92;
    return SizedBox(
      width: radius * 2 + 4,
      height: radius * 2 + 4,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          UserAvatar(
            name: group.first.actorName,
            url: group.first.actorAvatar,
            radius: radius,
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: badge.color,
                shape: BoxShape.circle,
                border: Border.all(color: context.eco.surface, width: 2),
              ),
              child: Icon(badge.icon, size: size * 0.52, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Post or My Day photo on the right.
class NotificationThumb extends StatelessWidget {
  const NotificationThumb({super.key, required this.path, this.size = 48});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: CachedNetworkImage(
        imageUrl: CommunityRepository.photoUrl(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => Container(
          width: size,
          height: size,
          color: context.eco.surfaceMuted,
        ),
      ),
    );
  }
}

/// One row in Activity. Unread rows have a light green background.
class NotificationTile extends StatelessWidget {
  const NotificationTile({
    super.key,
    required this.group,
    required this.age,
    required this.onTap,
    this.onFollowBack,
  });

  final NotificationGroup group;
  final String age;
  final VoidCallback onTap;

  /// Shown on follow rows when you don't follow the person yet.
  final VoidCallback? onFollowBack;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final n = group.first;
    final unread = group.unread;
    final bold = TextStyle(fontWeight: FontWeight.w800, color: eco.textPrimary);
    final snippet = n.snippet?.trim();
    final quoted =
        (n.kind == NotificationKind.postComment ||
                n.kind == NotificationKind.commentLike) &&
            snippet != null &&
            snippet.isNotEmpty
        ? ': “$snippet”'
        : (n.kind == NotificationKind.postComment ||
                  n.kind == NotificationKind.commentLike
              ? '.'
              : '');

    Widget? trailing;
    if (n.kind == NotificationKind.follow) {
      if (!n.iFollow && onFollowBack != null) {
        trailing = FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, 36),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: onFollowBack,
          child: const Text('Follow back'),
        );
      }
    } else if (n.photoPath != null && n.photoPath!.isNotEmpty) {
      trailing = NotificationThumb(path: n.photoPath!);
    }

    return Semantics(
      button: true,
      label: '${group.sentence} $age${unread ? ', unread' : ''}',
      excludeSemantics: true,
      child: Material(
        color: unread ? eco.accent.withValues(alpha: 0.08) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                NotificationAvatar(group: group),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: eco.textPrimary,
                          ),
                          children: [
                            TextSpan(text: n.actorName, style: bold),
                            if (group.others > 0) ...[
                              const TextSpan(text: ' and '),
                              TextSpan(
                                text:
                                    '${group.others} '
                                    '${group.others == 1 ? 'other' : 'others'}',
                                style: bold,
                              ),
                            ],
                            TextSpan(text: ' ${group.action}$quoted'),
                          ],
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        age,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: unread ? FontWeight.w800 : FontWeight.w500,
                          color: unread ? eco.accent : eco.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
