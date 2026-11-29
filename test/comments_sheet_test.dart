import 'package:ecowell/features/community/data/community_repository.dart';
import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/presentation/comments_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Place comments in memory; only what the comments sheet calls.
/// (Post comments open the Discussion page: post_discussion_test.dart.)
class _FakeRepo implements CommunityRepository {
  _FakeRepo(this.me);

  final String me;
  final placeComments = <PlaceComment>[];
  final deleted = <String>[];

  @override
  String get currentUserId => me;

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

PlaceComment _place(String id, String userId, String body) => PlaceComment(
  id: id,
  userId: userId,
  authorName: 'User $userId',
  body: body,
  createdAt: DateTime(2026, 11, 28),
);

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
