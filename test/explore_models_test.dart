import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/presentation/post_card.dart';
import 'package:ecowell/features/explore/presentation/trending_places_section.dart';
import 'package:flutter_test/flutter_test.dart';

FeedPost _post({
  int likes = 0,
  bool likedByMe = false,
  List<Map<String, dynamic>> likers = const [],
}) => FeedPost.fromJson({
  'id': 'p1',
  'created_at': '2026-11-28T01:00:00Z',
  'author': {'id': 'a', 'name': 'Ana R.'},
  'like_count': likes,
  'liked_by_me': likedByMe,
  'likers': likers,
});

void main() {
  group('postLikesLabel', () {
    test('invites the first like', () {
      expect(postLikesLabel(_post()), 'Be the first to like this');
    });

    test('puts you first when you liked it', () {
      expect(
        postLikesLabel(_post(likes: 24, likedByMe: true)),
        'You and 23 others liked this',
      );
      expect(postLikesLabel(_post(likes: 1, likedByMe: true)), 'You liked this');
      expect(
        postLikesLabel(_post(likes: 2, likedByMe: true)),
        'You and 1 other liked this',
      );
    });

    test('names the newest liker otherwise', () {
      expect(
        postLikesLabel(
          _post(
            likes: 3,
            likers: [
              {'name': 'Mark D.'},
            ],
          ),
        ),
        'Mark D. and 2 others liked this',
      );
    });

    test('falls back to a count without likers', () {
      expect(postLikesLabel(_post(likes: 5)), '5 likes');
    });
  });

  group('postTimeLabel', () {
    final now = DateTime(2026, 11, 29, 18);

    test('today and yesterday', () {
      expect(
        postTimeLabel(DateTime(2026, 11, 29, 12, 40), now: now),
        'Today at 12:40 PM',
      );
      expect(
        postTimeLabel(DateTime(2026, 11, 28, 9, 5), now: now),
        'Yesterday at 9:05 AM',
      );
    });

    test('older dates, with the year only when it differs', () {
      expect(
        postTimeLabel(DateTime(2026, 10, 19, 16, 5), now: now),
        'Oct 19 at 4:05 PM',
      );
      expect(
        postTimeLabel(DateTime(2025, 10, 19, 16, 5), now: now),
        'Oct 19, 2025 at 4:05 PM',
      );
    });
  });

  group('PostComment likes', () {
    test('reads like_count and liked_by_me, defaulting to none', () {
      final base = {
        'id': 'c1',
        'user_id': 'u',
        'author_name': 'Joy',
        'body': 'Hi',
        'created_at': '2026-11-28T01:00:00Z',
      };
      final plain = PostComment.fromJson(base);
      expect(plain.likeCount, 0);
      expect(plain.likedByMe, isFalse);

      final liked = PostComment.fromJson({
        ...base,
        'like_count': 3,
        'liked_by_me': true,
      });
      expect(liked.likeCount, 3);
      expect(liked.likedByMe, isTrue);
      expect(liked.copyWith(likeCount: 2, likedByMe: false).likeCount, 2);
    });
  });

  group('TrendingPlace', () {
    Map<String, dynamic> row({Object? avg = 2.1}) => {
      'visit_count': 14,
      'visitor_count': 9,
      'avg_reduction': avg,
      'place': {
        'id': 'g1',
        'name': 'Mini Forest',
        'category': 'garden',
        'lat': 6.93,
        'lng': 126.25,
        'boundary_geojson': null,
      },
    };

    test('parses totals and the place', () {
      final t = TrendingPlace.fromJson(row())!;
      expect(t.space.name, 'Mini Forest');
      expect(t.visitCount, 14);
      expect(t.visitorCount, 9);
      expect(t.avgReduction, 2.1);
    });

    test('skips a row without a place', () {
      expect(TrendingPlace.fromJson({'visit_count': 3}), isNull);
    });

    test('subtitle shows visits and the average stress change', () {
      expect(
        trendingSubtitle(TrendingPlace.fromJson(row())!),
        '14 visits · avg stress ↓2.1',
      );
      expect(
        trendingSubtitle(TrendingPlace.fromJson(row(avg: -1.5))!),
        '14 visits · avg stress ↑1.5',
      );
      expect(
        trendingSubtitle(TrendingPlace.fromJson(row(avg: null))!),
        '14 visits',
      );
    });
  });
}
