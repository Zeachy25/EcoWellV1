import 'package:ecowell/features/community/domain/follow_list_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a row from get_follow_list', () {
    final e = FollowListEntry.fromJson({
      'id': 'u2',
      'full_name': '  Mika Santos ',
      'avatar_url': '',
      'follows_me': true,
      'i_follow': false,
    });
    expect(e.id, 'u2');
    expect(e.name, 'Mika Santos');
    expect(e.avatarUrl, isNull);
    expect(e.followsMe, isTrue);
    expect(e.iFollow, isFalse);
    expect(e.copyWith(iFollow: true).iFollow, isTrue);
  });

  test('the list kinds match the RPC values', () {
    expect(FollowListKind.followers.value, 'followers');
    expect(FollowListKind.following.value, 'following');
  });
}
