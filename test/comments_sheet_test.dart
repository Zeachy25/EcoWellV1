import 'package:ecowell/features/community/data/community_repository.dart';
import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/presentation/comments_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Comments in memory; only what the comments sheet calls.
class _FakeRepo implements CommunityRepository {
  _FakeRepo(this.me);

  final String me;
  final postComments = <PostComment>[];
  final placeComments = <PlaceComment>[];
  final deleted = <String>[];

  @override
  String get currentUserId => me;

  @override
  Future<List<PostComment>> fetchComments(String postId) async =>
      List.of(postComments);

  @override
  Future<void> addComment(String postId, String body) async {
    postComments.add(_post('new', me, body));
  }

  @override
  Future<void> deleteComment(String commentId) async {
    deleted.add(commentId);
    postComments.removeWhere((c) => c.id == commentId);
  }

  @override
  Future<List<PlaceComment>> fetchPlaceComments(String placeId) async =>
      List.of(placeComments);

  @override
  Future<void> deletePlaceComment(String commentId) async {
    deleted.add(commentId);
    placeComments.removeWhere((c) => c.id == commentId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PostComment _post(String id, String userId, String body) => PostComment(
  id: id,
  userId: userId,
  authorName: 'User $userId',
  body: body,
  createdAt: DateTime(2026, 11, 28),
);

PlaceComment _place(String id, String userId, String body) => PlaceComment(
  id: id,
  userId: userId,
  authorName: 'User $userId',
  body: body,
  createdAt: DateTime(2026, 11, 28),
);

FeedPost _feedPost({required String authorId}) => FeedPost.fromJson({
  'id': 'post-1',
  'created_at': '2026-11-28T01:00:00Z',
  'author': {'id': authorId, 'name': 'Author'},
});

/// Pumps a button that opens the sheet, taps it and waits for the comments.
Future<void> _open(
  WidgetTester tester,
  _FakeRepo repo,
  void Function(BuildContext context) open,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [communityRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => open(context),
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
  testWidgets('lists comments and deletes your own', (tester) async {
    final repo = _FakeRepo('me')
      ..postComments.addAll([
        _post('c1', 'me', 'Lovely spot'),
        _post('c2', 'other', 'Agreed'),
      ]);
    var count = -1;
    await _open(tester, repo, (context) {
      showCommentsSheet(
        context,
        post: _feedPost(authorId: 'someone-else'),
        onCountChanged: (n) => count = n,
      );
    });

    expect(find.text('Lovely spot'), findsOneWidget);
    expect(find.text('Agreed'), findsOneWidget);
    // Not the post's author: only my own comment can be deleted.
    expect(find.byTooltip('Delete'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(repo.deleted, ['c1']);
    expect(find.text('Lovely spot'), findsNothing);
    expect(count, 1);
  });

  testWidgets("the post's author may delete every comment", (tester) async {
    final repo = _FakeRepo('me')
      ..postComments.addAll([_post('c1', 'a', 'One'), _post('c2', 'b', 'Two')]);
    await _open(tester, repo, (context) {
      showCommentsSheet(
        context,
        post: _feedPost(authorId: 'me'),
        onCountChanged: (_) {},
      );
    });
    expect(find.byTooltip('Delete'), findsNWidgets(2));
  });

  testWidgets('place comments: only your own can be deleted', (tester) async {
    final repo = _FakeRepo('me')
      ..placeComments.addAll([
        _place('p1', 'me', 'Quiet in the morning'),
        _place('p2', 'other', 'Busy at noon'),
      ]);
    await _open(tester, repo, (context) {
      showPlaceCommentsSheet(context, placeId: 'park', onCountChanged: (_) {});
    });
    expect(find.text('Busy at noon'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsOneWidget);
  });

  testWidgets('shows an empty message', (tester) async {
    await _open(tester, _FakeRepo('me'), (context) {
      showPlaceCommentsSheet(context, placeId: 'park', onCountChanged: (_) {});
    });
    expect(find.text('No comments yet. Say something kind!'), findsOneWidget);
  });
}
