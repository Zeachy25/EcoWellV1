/// What someone did.
enum NotificationKind {
  postLike('post_like'),
  postComment('post_comment'),
  commentLike('comment_like'),
  myDayLike('my_day_like'),
  follow('follow');

  const NotificationKind(this.value);
  final String value;

  static NotificationKind? parse(Object? v) {
    for (final k in values) {
      if (k.value == v) return k;
    }
    return null;
  }
}

/// One row from get_notifications.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.actorId,
    required this.actorName,
    this.actorAvatar,
    this.readAt,
    this.postId,
    this.commentId,
    this.myDayId,
    this.snippet,
    this.photoPath,
    this.iFollow = false,
  });

  final String id;
  final NotificationKind kind;
  final DateTime createdAt;
  final DateTime? readAt;
  final String actorId;
  final String actorName;
  final String? actorAvatar;
  final String? postId;
  final String? commentId;
  final String? myDayId;
  final String? snippet;

  /// Post or My Day photo inside the "post-media" bucket.
  final String? photoPath;

  /// You already follow the person (for "Follow back").
  final bool iFollow;

  bool get unread => readAt == null;

  static AppNotification? fromJson(Map<String, dynamic> j) {
    final kind = NotificationKind.parse(j['kind']);
    final actor = j['actor'];
    if (kind == null || actor is! Map) return null;
    final name = (actor['name'] as String?)?.trim();
    return AppNotification(
      id: j['id'] as String,
      kind: kind,
      createdAt:
          DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      readAt: DateTime.tryParse(j['read_at'] as String? ?? '')?.toLocal(),
      actorId: actor['id'] as String? ?? '',
      actorName: name == null || name.isEmpty ? 'Someone' : name,
      actorAvatar: actor['avatar_url'] as String?,
      postId: j['post_id'] as String?,
      commentId: j['comment_id'] as String?,
      myDayId: j['my_day_id'] as String?,
      snippet: j['snippet'] as String?,
      photoPath: j['photo_path'] as String?,
      iFollow: j['i_follow'] == true,
    );
  }

  AppNotification copyWith({DateTime? readAt, bool? iFollow}) =>
      AppNotification(
        id: id,
        kind: kind,
        createdAt: createdAt,
        readAt: readAt ?? this.readAt,
        actorId: actorId,
        actorName: actorName,
        actorAvatar: actorAvatar,
        postId: postId,
        commentId: commentId,
        myDayId: myDayId,
        snippet: snippet,
        photoPath: photoPath,
        iFollow: iFollow ?? this.iFollow,
      );
}

/// One row on screen: hearts on the same post or My Day are combined
/// ("Mika Santos and 4 others hearted your post"). Comments and follows
/// stay one per row.
class NotificationGroup {
  NotificationGroup(this.items);

  /// Newest first; never empty.
  final List<AppNotification> items;

  AppNotification get first => items.first;
  int get others => items.length - 1;
  bool get unread => items.any((n) => n.unread);
  List<String> get ids => [for (final n in items) n.id];

  /// The sentence after the name, e.g. "hearted your post."
  String get action => switch (first.kind) {
    NotificationKind.postLike => 'hearted your post.',
    NotificationKind.myDayLike => 'hearted your My Day.',
    NotificationKind.commentLike => 'hearted your comment',
    NotificationKind.postComment => 'commented',
    NotificationKind.follow => 'started following you.',
  };

  /// "Mika Santos and 4 others hearted your post." as plain text (for
  /// screen readers and the in-app alert).
  String get sentence {
    final who = others == 0
        ? first.actorName
        : '${first.actorName} and $others ${others == 1 ? 'other' : 'others'}';
    final quote = first.snippet == null || first.snippet!.trim().isEmpty
        ? '.'
        : ': “${first.snippet!.trim()}”';
    return switch (first.kind) {
      NotificationKind.postComment ||
      NotificationKind.commentLike => '$who $action$quote',
      _ => '$who $action',
    };
  }
}

/// Combines hearts on the same post / My Day / comment that are all unread
/// or all read; the list stays newest first.
List<NotificationGroup> groupNotifications(List<AppNotification> newestFirst) {
  final groups = <NotificationGroup>[];
  final byKey = <String, NotificationGroup>{};
  for (final n in newestFirst) {
    final target = switch (n.kind) {
      NotificationKind.postLike => n.postId,
      NotificationKind.myDayLike => n.myDayId,
      NotificationKind.commentLike => n.commentId,
      _ => null,
    };
    if (target == null) {
      groups.add(NotificationGroup([n]));
      continue;
    }
    final key = '${n.kind.value}|$target|${n.unread}';
    final g = byKey[key];
    if (g == null) {
      final created = NotificationGroup([n]);
      byKey[key] = created;
      groups.add(created);
    } else {
      g.items.add(n);
    }
  }
  return groups;
}

/// "2m", "14m", "1h", "Yesterday", "2d", then "Nov 28".
String notificationAge(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = n.difference(at);
  if (d.inMinutes < 1) return 'Now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(at.year, at.month, at.day);
  final days = today.difference(day).inDays;
  if (days == 1) return 'Yesterday';
  if (days < 7) return '${days}d';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[at.month - 1]} ${at.day}';
}
