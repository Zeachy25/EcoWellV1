import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/data/profile_providers.dart';
import '../domain/community_models.dart';

/// The "who liked it" avatars of a post after the signed-in user likes or
/// unlikes it: their avatar is added in front on a like and taken off on an
/// unlike, so the post is right at once without a refresh.
List<Liker> likersAfterToggle(
  WidgetRef ref,
  List<Liker> likers, {
  required bool liked,
  required String myId,
}) {
  final me = ref.read(profileProvider).value;
  final id = (me?['id'] as String?) ?? myId;
  final name = ((me?['full_name'] as String?) ?? '').trim();
  final avatar = me?['avatar_url'] as String?;

  bool isMe(Liker l) {
    if (l.userId != null && id.isNotEmpty) return l.userId == id;
    return name.isNotEmpty && l.name == name;
  }

  final others = likers.where((l) => !isMe(l)).toList();
  if (!liked) return others;
  return [
    Liker(userId: id, name: name.isEmpty ? 'You' : name, avatarUrl: avatar),
    ...others,
  ];
}
