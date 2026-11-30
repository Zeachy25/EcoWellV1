import 'package:ecowell/core/offline/connectivity_service.dart';
import 'package:ecowell/features/community/data/community_repository.dart';
import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/presentation/post_discussion_screen.dart';
import 'package:ecowell/features/home/data/profile_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Comments and likes in memory; only what the Discussion page calls.
class _FakeRepo implements CommunityRepository {
  _FakeRepo(this.me);

  final String me;
  final comments = <PostComment>[];
  final deleted = <String>[];
  final commentLikes = <String, bool>{};
  final postLikes = <bool>[];

  @override
  String get currentUserId => me;

  @override
  Future<List<PostComment>> fetchComments(String postId) async =>
      List.of(comments);

  @override
  Future<void> addComment(String postId, String body) async {
    comments.add(_comment('new', me, body));
  }

  @override
  Future<void> deleteComment(String commentId) async {
    deleted.add(commentId);
    comments.removeWhere((c) => c.id == commentId);
  }

  @override
  Future<void> setCommentLike(String commentId, bool like) async {
    commentLikes[commentId] = like;
  }

  @override
  Future<void> setLike(String postId, bool like) async {
    postLikes.add(like);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Online extends IsOnlineNotifier {
  @override
  bool build() => true;
}

PostComment _comment(String id, String userId, String body, {int likes = 0}) =>
    PostComment(
      id: id,
      userId: userId,
      authorName: 'User $userId',
      body: body,
      createdAt: DateTime(2026, 11, 28),
      likeCount: likes,
    );

FeedPost _feedPost({required String authorId, int likes = 0}) =>
    FeedPost.fromJson({
      'id': 'post-1',
      'created_at': '2026-11-28T01:00:00Z',
      'author': {'id': authorId, 'name': 'Author'},
      'caption': 'Quiet lunch break',
      'place_name': 'Mini Forest',
      'like_count': likes,
    });

/// Opens the Discussion page of [post] and waits for the comments.
Future<List<FeedPost>> _open(
  WidgetTester tester,
  _FakeRepo repo,
  FeedPost post,
) async {
  final changes = <FeedPost>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        communityRepositoryProvider.overrideWithValue(repo),
        profileProvider.overrideWith((ref) async => <String, dynamic>{}),
        isOnlineProvider.overrideWith(_Online.new),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPostDiscussion(
                context,
                post: post,
                onPostChanged: changes.add,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return changes;
}

void main() {
  testWidgets('lists comments and deletes your own after confirming', (
    tester,
  ) async {
    final repo = _FakeRepo('me')
      ..comments.addAll([
        _comment('c1', 'me', 'Lovely spot'),
        _comment('c2', 'other', 'Agreed'),
      ]);
    final changes = await _open(
      tester,
      repo,
      _feedPost(authorId: 'someone-else'),
    );

    expect(find.text('Discussion'), findsOneWidget);
    expect(find.text('Quiet lunch break'), findsOneWidget);
    expect(find.text('Lovely spot'), findsOneWidget);
    expect(find.text('Agreed'), findsOneWidget);
    // Not the post's author: only my own comment can be deleted.
    expect(find.byTooltip('Delete comment'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(repo.deleted, ['c1']);
    expect(find.text('Lovely spot'), findsNothing);
    expect(changes.last.commentCount, 1);
  });

  testWidgets("the post's author may delete every comment", (tester) async {
    final repo = _FakeRepo('me')
      ..comments.addAll([
        _comment('c1', 'a', 'One'),
        _comment('c2', 'b', 'Two'),
      ]);
    await _open(tester, repo, _feedPost(authorId: 'me'));
    expect(find.byTooltip('Delete comment'), findsNWidgets(2));
  });

  testWidgets('hearts a comment and shows its new count', (tester) async {
    final repo = _FakeRepo('me')
      ..comments.add(_comment('c1', 'other', 'Agreed', likes: 1));
    await _open(tester, repo, _feedPost(authorId: 'other'));

    expect(find.text('1 like'), findsOneWidget);
    await tester.tap(find.byTooltip('Like comment'));
    await tester.pumpAndSettle();

    expect(repo.commentLikes, {'c1': true});
    expect(find.text('2 likes'), findsOneWidget);
    expect(find.byTooltip('Unlike comment'), findsOneWidget);
  });

  testWidgets('likes the post and reports it back', (tester) async {
    final repo = _FakeRepo('me');
    final changes = await _open(
      tester,
      repo,
      _feedPost(authorId: 'other', likes: 4),
    );

    await tester.tap(find.byTooltip('Like'));
    await tester.pumpAndSettle();

    expect(repo.postLikes, [true]);
    expect(changes.last.likedByMe, isTrue);
    expect(changes.last.likeCount, 5);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('sends a comment', (tester) async {
    final repo = _FakeRepo('me');
    final changes = await _open(tester, repo, _feedPost(authorId: 'other'));
    expect(find.text('No comments yet. Say something kind!'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'See you there');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(find.text('See you there'), findsOneWidget);
    expect(changes.last.commentCount, 1);
  });
}
