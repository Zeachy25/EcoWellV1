import 'package:ecowell/core/theme.dart';
import 'package:ecowell/features/community/domain/place_rating.dart';
import 'package:ecowell/features/community/presentation/place_rating_card.dart';
import 'package:ecowell/features/explore/domain/community_place.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row() => {
  'id': 'up-1',
  'name': 'Dahican, Mati City',
  'address': null,
  'lat': 6.95,
  'lng': 126.25,
  'user_count': 5,
  'very_calming': 3,
  'calming': 1,
  'okay': 1,
  'not_calming': 0,
  'not_nature': 0,
  'quiet_avg': 4.2,
  'quiet_count': 4,
  'photo_path': 'u-1/a.jpg',
  'photo_post_id': 'p-1',
  'photo_by': 'Ana',
};

void main() {
  test('a community place shows the share that found it calming', () {
    final p = CommunityPlace.tryParse(_row())!;
    expect(p.calmingShare, '4 of 5');
    expect(p.peopleText, '5 people shared photos');
    expect(p.quietAvg, 4.2);
    expect(p.address, isNull);
  });

  test('broken rows are left out', () {
    expect(CommunityPlace.parseList([_row(), {'id': 'x'}, null]).length, 1);
    expect(CommunityPlace.parseList(null), isEmpty);
  });

  test('"Not a nature spot" is complete and sends no quiet level', () {
    const r = PlaceRating(calm: CalmAnswer.notNature);
    expect(r.isComplete, isTrue);
    const d = PlaceRatingDraft(rating: r, source: LocationSource.manual);
    expect(d.toParams()['p_quiet_level'], isNull);
    expect(d.toParams()['p_location_source'], 'manual');
  });

  testWidgets('two taps finish the rating, Change starts again', (t) async {
    PlaceRating? rating;
    await t.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => PlaceRatingCard(
              rating: rating,
              enabled: true,
              onChanged: (r) => setState(() => rating = r),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Very calming'));
    await t.pump();
    expect(find.text('How quiet was it?'), findsOneWidget);
    await t.tap(find.text('Quiet'));
    await t.pump();
    expect(rating!.quiet, 4);
    expect(find.text('Very calming · Quiet'), findsOneWidget);
    await t.tap(find.text('Change'));
    await t.pump();
    expect(find.text('How calming is this place?'), findsOneWidget);
  });
}
