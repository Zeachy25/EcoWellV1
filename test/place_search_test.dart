import 'package:ecowell/features/map/domain/green_space.dart';
import 'package:ecowell/features/map/domain/place_search.dart';
import 'package:flutter_test/flutter_test.dart';

GreenSpace _space(
  String id,
  String name, {
  String? category,
  String? address,
  String? description,
}) => GreenSpace(
  id: id,
  name: name,
  lat: 6.93,
  lng: 126.25,
  boundary: const [],
  category: category,
  address: address,
  description: description,
);

void main() {
  final forest = _space(
    'a',
    'Mini Forest',
    category: 'garden',
    address: 'Martinez, Dahican',
  );
  final mangrove = _space(
    'b',
    'Guang-Guang Mangrove Park',
    category: 'mangrove',
    description: 'Sea breeze and birds',
  );
  final trail = _space('c', 'Tate Trail', category: 'trail');
  final unknown = _space('d', 'Somewhere');
  final all = [forest, mangrove, trail, unknown];

  group('matchesPlaceQuery', () {
    test('matches name, category, address and description', () {
      expect(matchesPlaceQuery(forest, 'mini'), isTrue);
      expect(matchesPlaceQuery(forest, 'GARDEN'), isTrue);
      expect(matchesPlaceQuery(forest, 'dahican'), isTrue);
      expect(matchesPlaceQuery(mangrove, 'breeze'), isTrue);
      expect(matchesPlaceQuery(trail, 'beach'), isFalse);
    });

    test('an empty or blank query matches everything', () {
      expect(matchesPlaceQuery(trail, ''), isTrue);
      expect(matchesPlaceQuery(trail, '   '), isTrue);
    });
  });

  group('filterPlaces', () {
    test('combines the search and the category, keeping the order', () {
      expect(filterPlaces(all, query: 'park'), [mangrove]);
      expect(filterPlaces(all, category: 'trail'), [trail]);
      expect(filterPlaces(all, query: 'forest', category: 'trail'), isEmpty);
      expect(filterPlaces(all), all);
    });
  });

  group('placeCategories', () {
    test('lists only present categories in a fixed order', () {
      expect(placeCategories(all), ['garden', 'mangrove', 'trail']);
      expect(
        placeCategories([_space('x', 'X', category: 'lake'), forest]),
        ['garden', 'lake'],
      );
    });
  });

  test('categoryPluralLabel', () {
    expect(categoryPluralLabel('park'), 'Parks');
    expect(categoryPluralLabel('beach'), 'Beaches');
    expect(categoryPluralLabel('mangrove'), 'Mangroves');
  });

  test('walkMinutes is at least one minute', () {
    expect(walkMinutes(10), 1);
    expect(walkMinutes(400), 5);
    expect(walkMinutes(1600), 20);
  });
}
