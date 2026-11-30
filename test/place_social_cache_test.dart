import 'package:ecowell/features/community/domain/community_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PlaceSocial cache data preserves likes and current-user like state', () {
    const social = PlaceSocial(placeId: 'park-1', likeCount: 2, likedByMe: true);

    final restored = PlaceSocial.fromJson(social.toJson());

    expect(restored.placeId, 'park-1');
    expect(restored.likeCount, 2);
    expect(restored.likedByMe, isTrue);
  });

  test('PlaceSocial.none has no likes', () {
    const social = PlaceSocial.none('park-2');
    expect(social.likeCount, 0);
    expect(social.likedByMe, isFalse);
  });
}
