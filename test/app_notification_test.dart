import 'package:ecowell/features/notifications/domain/app_notification.dart';
import 'package:flutter_test/flutter_test.dart';

AppNotification _n(
  String id,
  NotificationKind kind, {
  String actor = 'Mika Santos',
  String? post,
  String? myDay,
  String? snippet,
  bool read = false,
  int minutesAgo = 0,
}) => AppNotification(
  id: id,
  kind: kind,
  createdAt: DateTime(2026, 12, 3, 12).subtract(Duration(minutes: minutesAgo)),
  readAt: read ? DateTime(2026, 12, 3, 12) : null,
  actorId: actor,
  actorName: actor,
  postId: post,
  myDayId: myDay,
  snippet: snippet,
);

void main() {
  test('reads a row from get_notifications', () {
    final n = AppNotification.fromJson({
      'id': 'a',
      'kind': 'post_comment',
      'created_at': '2026-12-03T04:00:00Z',
      'read_at': null,
      'post_id': 'p1',
      'snippet': 'So peaceful here!',
      'actor': {'id': 'u1', 'name': ' Jon Ramos ', 'avatar_url': null},
      'i_follow': true,
    })!;
    expect(n.kind, NotificationKind.postComment);
    expect(n.actorName, 'Jon Ramos');
    expect(n.unread, isTrue);
    expect(n.iFollow, isTrue);
    expect(AppNotification.fromJson({'id': 'b', 'kind': 'nope'}), isNull);
  });

  test('hearts on the same post combine; comments stay separate', () {
    final groups = groupNotifications([
      _n('1', NotificationKind.postLike, post: 'p1'),
      _n('2', NotificationKind.postComment, post: 'p1', actor: 'Jon Ramos'),
      _n('3', NotificationKind.postLike, post: 'p1', actor: 'Lia Cruz'),
      _n('4', NotificationKind.postLike, post: 'p2', actor: 'Ken Uy'),
      _n('5', NotificationKind.postComment, post: 'p1', actor: 'Bea Lim'),
    ]);
    expect(groups.length, 4);
    expect(groups.first.ids, ['1', '3']);
    expect(groups.first.sentence, 'Mika Santos and 1 other hearted your post.');
  });

  test('read and unread hearts are not combined', () {
    final groups = groupNotifications([
      _n('1', NotificationKind.myDayLike, myDay: 'd1'),
      _n('2', NotificationKind.myDayLike, myDay: 'd1', read: true),
    ]);
    expect(groups.length, 2);
    expect(groups.first.sentence, 'Mika Santos hearted your My Day.');
  });

  test('comment sentence quotes the comment', () {
    final g = NotificationGroup([
      _n('1', NotificationKind.postComment, post: 'p', snippet: 'Where is this?'),
    ]);
    expect(g.sentence, 'Mika Santos commented: “Where is this?”');
  });

  test('ages read like the design', () {
    final now = DateTime(2026, 12, 3, 12);
    expect(notificationAge(now.subtract(const Duration(minutes: 2)), now: now), '2m');
    expect(notificationAge(now.subtract(const Duration(hours: 1)), now: now), '1h');
    expect(notificationAge(DateTime(2026, 12, 2, 9), now: now), 'Yesterday');
    expect(notificationAge(DateTime(2026, 12, 1, 9), now: now), '2d');
    expect(notificationAge(DateTime(2026, 11, 20), now: now), 'Nov 20');
  });
}
