/// Which list on the Followers / Following screen.
enum FollowListKind {
  followers('followers'),
  following('following');

  const FollowListKind(this.value);

  /// The value the get_follow_list RPC expects.
  final String value;
}

/// One person in a Followers or Following list.
class FollowListEntry {
  const FollowListEntry({
    required this.id,
    required this.name,
    this.avatarUrl,
    required this.followsMe,
    required this.iFollow,
  });

  final String id;
  final String name;
  final String? avatarUrl;

  /// They follow the signed-in user ("Follows you", "Follow back").
  final bool followsMe;

  /// The signed-in user follows them ("Following").
  final bool iFollow;

  FollowListEntry copyWith({bool? iFollow}) => FollowListEntry(
    id: id,
    name: name,
    avatarUrl: avatarUrl,
    followsMe: followsMe,
    iFollow: iFollow ?? this.iFollow,
  );

  factory FollowListEntry.fromJson(Map<String, dynamic> json) {
    final avatar = (json['avatar_url'] as String?)?.trim();
    return FollowListEntry(
      id: json['id'] as String? ?? '',
      name: (json['full_name'] as String?)?.trim() ?? '',
      avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
      followsMe: json['follows_me'] as bool? ?? false,
      iFollow: json['i_follow'] as bool? ?? false,
    );
  }
}
