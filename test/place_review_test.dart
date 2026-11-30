import 'package:ecowell/features/reviews/domain/place_review.dart';
import 'package:ecowell/features/reviews/presentation/place_review_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlaceReview _review({int? rating = 4, String? updatedAt}) => PlaceReview.fromJson({
  'id': 'r1',
  'place_id': 'park',
  'user_id': 'u1',
  'rating': rating,
  'quiet_level': 4,
  'tags': ['birdsong', 'unknown_tag'],
  'body': '  Calm at noon.  ',
  'created_at': '2026-11-24T02:00:00Z',
  'updated_at': updatedAt ?? '2026-11-24T02:00:00Z',
  'author_name': 'Ana R.',
});

Future<void> _pumpForm(
  WidgetTester tester, {
  PlaceReview? existing,
  required ValueChanged<ReviewInput> onSubmit,
  VoidCallback? onKeepOld,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlaceReviewForm(
          placeName: 'Mini Forest',
          existing: existing,
          onSubmit: onSubmit,
          onKeepOld: onKeepOld,
        ),
      ),
    ),
  );
}

void main() {
  group('quiet labels', () {
    test('average quiet level maps to the five labels', () {
      expect(quietLabelFor(1.0), 'Very noisy');
      expect(quietLabelFor(1.5), 'Noisy');
      expect(quietLabelFor(2.5), 'Okay');
      expect(quietLabelFor(4.2), 'Quiet');
      expect(quietLabelFor(4.5), 'Very quiet');
      expect(quietLabelForLevel(9), 'Very quiet');
    });

    test('review summary label', () {
      expect(reviewSummaryLabel(null, 0), 'No reviews yet');
      expect(reviewSummaryLabel(null, 3), '3 reviews');
      expect(reviewSummaryLabel(4.46, 1), '4.5 · 1 review');
    });
  });

  group('models', () {
    test('PlaceReview keeps known tags, trims text and spots edits', () {
      final r = _review();
      expect(r.tags, ['birdsong']);
      expect(r.body, 'Calm at noon.');
      expect(r.edited, isFalse);
      expect(_review(updatedAt: '2026-11-30T02:00:00Z').edited, isTrue);
      expect(_review(rating: null).rating, isNull);
    });

    test('ReviewSummary reads counts, tags and the own review', () {
      final s = ReviewSummary.fromJson({
        'review_count': 12,
        'rating_avg': 4.5,
        'quiet_avg': 4.62,
        'stars': [0, 0, 1, 4, 7],
        'tags': [
          {'tag': 'birdsong', 'count': 9},
          {'tag': 'nope', 'count': 3},
        ],
        'mine': {
          'id': 'r1',
          'place_id': 'park',
          'user_id': 'u1',
          'rating': 4,
          'quiet_level': 4,
          'tags': <String>[],
          'created_at': '2026-11-24T02:00:00Z',
          'updated_at': '2026-11-24T02:00:00Z',
        },
      });
      expect(s.reviewCount, 12);
      expect(s.ratedCount, 12);
      expect(s.tagCounts, [('birdsong', 9)]);
      expect(s.mine?.rating, 4);
      expect(quietLabelFor(s.quietAvg!), 'Very quiet');
    });

    test('ReviewInput survives the offline queue', () {
      const input = ReviewInput(
        rating: 5,
        quietLevel: 3,
        tags: ['shade'],
        body: 'Nice',
      );
      final back = ReviewInput.fromJson(input.toJson());
      expect(back.rating, 5);
      expect(back.quietLevel, 3);
      expect(back.tags, ['shade']);
      expect(back.body, 'Nice');
    });
  });

  group('PlaceReviewForm', () {
    testWidgets('needs both stars and a quiet level before posting', (
      tester,
    ) async {
      ReviewInput? sent;
      await _pumpForm(tester, onSubmit: (i) => sent = i);

      expect(find.text('Review Mini Forest'), findsOneWidget);
      final post = find.widgetWithText(FilledButton, 'Post review');
      expect(tester.widget<FilledButton>(post).onPressed, isNull);

      await tester.tap(find.byTooltip('5 stars: Amazing'));
      await tester.pump();
      expect(tester.widget<FilledButton>(post).onPressed, isNull);

      await tester.tap(find.text('Quiet'));
      await tester.tap(find.text('Shade'));
      await tester.pump();
      await tester.tap(post);

      expect(sent?.rating, 5);
      expect(sent?.quietLevel, 4);
      expect(sent?.tags, ['shade']);
      expect(sent?.body, isNull);
    });

    testWidgets('an earlier review starts filled in and can be kept', (
      tester,
    ) async {
      ReviewInput? sent;
      var kept = false;
      await _pumpForm(
        tester,
        existing: _review(),
        onSubmit: (i) => sent = i,
        onKeepOld: () => kept = true,
      );

      expect(find.text('Update your review'), findsOneWidget);

      await tester.tap(find.text('Keep old'));
      expect(kept, isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Update review'));
      expect(sent?.rating, 4);
      expect(sent?.quietLevel, 4);
      expect(sent?.tags, ['birdsong']);
      expect(sent?.body, 'Calm at noon.');
    });
  });
}
