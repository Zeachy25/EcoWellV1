import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:ecowell/features/community/domain/user_place.dart';
import 'package:ecowell/features/community/presentation/place_picker_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _post({
  String? placeId,
  String? placeName,
  Map<String, dynamic>? userPlace,
}) => {
  'id': 'p-1',
  'caption': 'Sunset',
  'created_at': '2026-01-01T00:00:00Z',
  'author': {'id': 'u-1', 'name': 'Ana Cruz', 'avatar_url': null},
  'place_id': placeId,
  'place_name': placeName,
  'photos': ['u-1/a.jpg'],
  'like_count': 0,
  'comment_count': 0,
  'liked_by_me': false,
  'likers': <Map<String, dynamic>>[],
  'user_place': userPlace,
};

Map<String, dynamic> _myDay({String? placeName}) => {
  'id': 'd-1',
  'user_id': 'u-1',
  'author_name': 'Ana Cruz',
  'photo_path': 'u-1/myday_1.jpg',
  'place_name': placeName,
  'created_at': '2026-01-01T00:00:00Z',
  'expires_at': '2026-01-02T00:00:00Z',
  'viewed_by_me': false,
  'view_count': 0,
};

void main() {
  group('cleanPlaceName', () {
    test('trims and collapses spaces', () {
      expect(cleanPlaceName("  Lola's   backyard "), "Lola's backyard");
    });

    test('empty is no place', () {
      expect(cleanPlaceName('   '), isNull);
      expect(cleanPlaceName(null), isNull);
    });

    test('at most 60 characters', () {
      expect(cleanPlaceName('a' * 80)!.length, kMaxPlaceNameLength);
    });
  });

  group('posts with an optional place', () {
    test('a green space shows and links', () {
      final p = FeedPost.fromJson(
        _post(placeId: 'g-1', placeName: 'Mini Forest'),
      );
      expect(p.hasPlace, isTrue);
      expect(p.showsPlaceName, isTrue);
      expect(p.placeName, 'Mini Forest');
    });

    test('a typed place shows, without a link', () {
      final p = FeedPost.fromJson(_post(placeName: "Lola's backyard"));
      expect(p.hasPlace, isFalse);
      expect(p.showsPlaceName, isTrue);
      expect(p.placeName, "Lola's backyard");
    });

    test('a place people added carries its pin', () {
      final p = FeedPost.fromJson(
        _post(
          placeName: "Lola's Garden",
          userPlace: {
            'id': 'up-1',
            'name': "Lola's Garden",
            'lat': 6.95,
            'lng': 126.21,
          },
        ),
      );
      expect(p.hasPlace, isFalse); // not a green space page
      expect(p.showsPlaceName, isTrue);
      expect(p.userPlace?.id, 'up-1');
      expect(p.userPlace?.lat, 6.95);
    });

    test('a broken user place is ignored', () {
      final p = FeedPost.fromJson(
        _post(placeName: 'X', userPlace: {'id': 'up-1', 'name': 'X'}),
      );
      expect(p.userPlace, isNull);
    });

    test('no place: nothing shown (not "Green space")', () {
      final p = FeedPost.fromJson(_post());
      expect(p.showsPlaceName, isFalse);
      expect(p.placeName, isEmpty);
    });
  });

  group('My Day with an optional place', () {
    test('keeps the place name', () {
      expect(
        MyDayItem.fromJson(_myDay(placeName: 'Mini Forest')).placeName,
        'Mini Forest',
      );
    });

    test('no place is null', () {
      expect(MyDayItem.fromJson(_myDay()).placeName, isNull);
      expect(MyDayItem.fromJson(_myDay(placeName: ' ')).placeName, isNull);
    });
  });

  group('Google place search results', () {
    test('a suggestion with its address and distance', () {
      final s = PlaceSuggestion.fromJson({
        'placeId': 'ChIJ123',
        'name': 'Dahican Beach',
        'address': 'Mati, Davao Oriental',
        'distanceMeters': 5300,
      });
      expect(s.name, 'Dahican Beach');
      expect(s.address, 'Mati, Davao Oriental');
      expect(s.distanceMeters, 5300);
    });

    test('a saved place keeps its address; an empty one is null', () {
      final withAddress = UserPlace.fromJson({
        'id': 'up-1',
        'name': 'Dahican Beach',
        'lat': 6.9,
        'lng': 126.3,
        'address': 'Mati, Davao Oriental',
      });
      final without = UserPlace.fromJson({
        'id': 'up-2',
        'name': "Lola's Garden",
        'lat': 6.9,
        'lng': 126.3,
        'address': '  ',
      });
      expect(withAddress.address, 'Mati, Davao Oriental');
      expect(without.address, isNull);
    });
  });
}
