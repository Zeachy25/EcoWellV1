import 'package:ecowell/core/offline/connectivity_service.dart';
import 'package:ecowell/features/community/data/community_repository.dart';
import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/presentation/post_likers_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Likers in memory; only what the "Liked by" sheet calls.
class _FakeRepo implements CommunityRepository {
  _FakeRepo(this.me, this.likers);

  final String me;
  final List<PostLiker> likers;
  final follows = <String, bool>{};

  @override
  String get currentUserId => me;

  @override
  Future<List<PostLiker>> fetchPostLikers(
    String postId, {
    DateTime? before,
    int limit = 30,
  }) async => before == null ? List.of(likers) : const [];

  @override
  Future<void> setFollow(String userId, bool follow) async {
    follows[userId] = follow;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Online extends IsOnlineNotifier {
  @override
  bool build() => true;
}

PostLiker _liker(String id, String name, {bool following = false}) =>
    PostLiker(
      id: id,
      name: name,
      likedAt: DateTime(2026, 11, 28),
      following: following,
    );

FeedPost _post(int likes) => FeedPost.fromJson({
  'id': 'post-1',
  'created_at': '2026-11-28T01:00:00Z',
  'author': {'id': 'author', 'name': 'Author'},
  'like_count': likes,
});

Future<void> _open(WidgetTester tester, _FakeRepo repo, FeedPost post) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        communityRepositoryProvider.overrideWithValue(repo),
        isOnlineProvider.overrideWith(_Online.new),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPostLikersSheet(context, post: post),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('PostLiker reads the RPC row', () {
    final l = PostLiker.fromJson({
      'id': 'u1',
      'name': 'Mark D.',
      'avatar_url': null,
      'liked_at': '2026-11-28T01:00:00Z',
      'following': true,
    });
    expect(l.name, 'Mark D.');
    expect(l.following, isTrue);
    expect(l.copyWith(following: false).following, isFalse);
  });

  testWidgets('lists everyone who liked the post, you without a button', (
    tester,
  ) async {
    final repo = _FakeRepo('me', [
      _liker('me', 'Jay C.'),
      _liker('u1', 'Mark D.', following: true),
      _liker('u2', 'Joy S.'),
    ]);
    await _open(tester, repo, _post(3));

    expect(find.text('Jay C. (you)'), findsOneWidget);
    expect(find.text('Mark D.'), findsOneWidget);
    expect(find.text('Joy S.'), findsOneWidget);
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('follows someone from the list', (tester) async {
    final repo = _FakeRepo('me', [_liker('u2', 'Joy S.')]);
    await _open(tester, repo, _post(1));

    await tester.tap(find.text('Follow'));
    await tester.pumpAndSettle();

    expect(repo.follows, {'u2': true});
    expect(find.text('Following'), findsOneWidget);
  });
}
