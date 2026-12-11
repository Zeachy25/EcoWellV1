import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/offline/json_cache.dart';
import '../../auth/domain/person_name.dart';
import '../domain/follow_list_entry.dart';
import '../domain/user_profile.dart';

/// Reads and edits Facebook-style profile headers (bio, avatar, cover).
class UserProfileRepository {
  UserProfileRepository(this._client, this._cache);

  final SupabaseClient _client;
  final JsonCache _cache;

  String get currentUserId => _client.auth.currentUser?.id ?? '';

  /// One page of [userId]'s followers or the people they follow, sorted by
  /// name. [search] matches part of a name.
  Future<List<FollowListEntry>> fetchFollowList(
    String userId,
    FollowListKind kind, {
    String search = '',
    int limit = 50,
    int offset = 0,
  }) async {
    final res = await _client
        .rpc(
          'get_follow_list',
          params: {
            'p_user': userId,
            'p_kind': kind.value,
            'p_search': search.trim().isEmpty ? null : search.trim(),
            'p_limit': limit,
            'p_offset': offset,
          },
        )
        .timeout(const Duration(seconds: 8));
    return [
      for (final r in (res as List<dynamic>))
        FollowListEntry.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }

  /// Removes [followerId] from the signed-in user's followers.
  Future<void> removeFollower(String followerId) async {
    await _client
        .rpc('remove_follower', params: {'p_follower': followerId})
        .timeout(const Duration(seconds: 8));
  }

  /// The public header of [userId], or null when the id does not exist.
  /// The last fetched copy is kept on the phone, so a profile that was
  /// opened while online still shows without a connection. If it's the
  /// current user and never cached/offline, fall back to auth metadata.
  Future<UserProfile?> fetchProfile(String userId) async {
    try {
      final res = await _client
          .rpc('get_profile', params: {'p_user_id': userId})
          .timeout(const Duration(seconds: 8));
      if (res == null) return null;
      final map = Map<String, dynamic>.from(res as Map);
      await _cache.write(CacheKeys.userProfile(userId), map);
      return UserProfile.fromJson(map);
    } catch (e) {
      logDebug('Profile fetch failed, trying cache: $e');
      final cached = await _cache.read(CacheKeys.userProfile(userId));
      if (cached is Map) {
        return UserProfile.fromJson(Map<String, dynamic>.from(cached));
      }

      if (userId == currentUserId) {
        final user = _client.auth.currentUser;
        if (user != null) {
          final meta = user.userMetadata ?? const {};
          final name =
              meta['full_name'] ??
              meta['name'] ??
              meta['display_name'] ??
              (user.email?.split('@').first) ??
              '';
          final avatar = meta['avatar_url'] ?? meta['picture'];
          final map = <String, dynamic>{
            'id': user.id,
            'full_name': name,
            'avatar_url': avatar,
            'cover_url': null,
            'bio': null,
            'follower_count': 0,
            'following_count': 0,
            'post_count': 0,
            'followed_by_me': false,
            'joined_at': user.createdAt,
          };
          return UserProfile.fromJson(map);
        }
      }
      rethrow;
    }
  }

  /// Saves the name/bio and (when picked) uploads the new photos, then
  /// removes the replaced files. Returns the fresh profile from the server.
  Future<UserProfile?> saveProfile({
    required String name,
    PersonName? parts,
    String? bio,
    XFile? avatar,
    XFile? cover,
    String? oldAvatarUrl,
    String? oldCoverUrl,
  }) async {
    final updates = <String, dynamic>{
      'full_name': name,
      'bio': bio,
      // First, middle initial, last, suffix (supabase/name_parts.sql).
      ...?parts?.toColumns(),
    };

    String? newAvatarUrl;
    String? newCoverUrl;
    if (avatar != null) newAvatarUrl = await _upload(avatar, 'avatars');
    if (cover != null) newCoverUrl = await _upload(cover, 'covers');
    if (newAvatarUrl != null) updates['avatar_url'] = newAvatarUrl;
    if (newCoverUrl != null) updates['cover_url'] = newCoverUrl;

    try {
      await _client.from('profiles').update(updates).eq('id', currentUserId);
    } on PostgrestException catch (e) {
      // name_parts.sql not run yet: save the joined name only.
      if (e.code != '42703' || parts == null) rethrow;
      logDebug('Name columns missing, saving full_name only: $e');
      updates.removeWhere(
        (k, _) => const {
          'first_name',
          'middle_initial',
          'last_name',
          'suffix',
        }.contains(k),
      );
      await _client.from('profiles').update(updates).eq('id', currentUserId);
    }

    // Best-effort cleanup of the files that are no longer used.
    await _removeReplaced(oldAvatarUrl, newAvatarUrl, 'avatars');
    await _removeReplaced(oldCoverUrl, newCoverUrl, 'covers');

    return fetchProfile(currentUserId);
  }

  /// Uploads one photo into the caller's own folder and returns its
  /// public URL (same pattern as CommunityRepository.createPost).
  Future<String> _upload(XFile file, String bucket) async {
    final isPng = file.name.toLowerCase().endsWith('.png');
    final path =
        '$currentUserId/${DateTime.now().millisecondsSinceEpoch}.${isPng ? 'png' : 'jpg'}';
    final bytes = await file.readAsBytes();
    await _client.storage
        .from(bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: isPng ? 'image/png' : 'image/jpeg',
          ),
        );
    return _client.storage.from(bucket).getPublicUrl(path);
  }

  Future<void> _removeReplaced(
    String? oldUrl,
    String? newUrl,
    String bucket,
  ) async {
    if (oldUrl == null || newUrl == null || oldUrl == newUrl) return;
    final marker = '/object/public/$bucket/';
    final i = oldUrl.indexOf(marker);
    if (i < 0) return;
    try {
      await _client.storage.from(bucket).remove([
        oldUrl.substring(i + marker.length),
      ]);
    } catch (e) {
      logDebug('Could not remove old $bucket file: $e');
    }
  }

  /// The signed-in user's name in parts, for Edit Profile. Accounts made
  /// before the separate fields (or with Google) are split from full_name.
  Future<PersonName> fetchNameParts(String fallbackFullName) async {
    try {
      final row = await _client
          .from('profiles')
          .select('full_name, first_name, middle_initial, last_name, suffix')
          .eq('id', currentUserId)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      final first = (row?['first_name'] as String?)?.trim() ?? '';
      final full = (row?['full_name'] as String?) ?? fallbackFullName;
      if (first.isEmpty) return PersonName.fromFull(full);
      return PersonName(
        first: first,
        middleInitial: (row?['middle_initial'] as String?) ?? '',
        last: (row?['last_name'] as String?) ?? '',
        suffix: (row?['suffix'] as String?) ?? '',
      );
    } catch (e) {
      logDebug('Name parts not loaded, splitting the full name: $e');
      return PersonName.fromFull(fallbackFullName);
    }
  }

  /// Replaces the profile picture or cover with [file] (from the photo
  /// menu on the profile) and removes the old file.
  Future<void> setPhoto(
    ProfilePhotoKind kind,
    XFile file, {
    String? oldUrl,
  }) async {
    final url = await _upload(file, kind.bucket);
    await _client
        .from('profiles')
        .update({kind.column: url})
        .eq('id', currentUserId);
    await _removeReplaced(oldUrl, url, kind.bucket);
  }

  /// Removes the profile picture or cover: the profile shows the letter or
  /// the green cover again.
  Future<void> removePhoto(ProfilePhotoKind kind, {String? oldUrl}) async {
    await _client
        .from('profiles')
        .update({kind.column: null})
        .eq('id', currentUserId);
    await _removeReplaced(oldUrl, '', kind.bucket);
  }
}

/// The two photos on a profile.
enum ProfilePhotoKind {
  avatar('avatar_url', 'avatars'),
  cover('cover_url', 'covers');

  const ProfilePhotoKind(this.column, this.bucket);

  /// Column in public.profiles.
  final String column;

  /// Storage bucket the file lives in.
  final String bucket;
}

final userProfileRepositoryProvider = Provider<UserProfileRepository>(
  (ref) => UserProfileRepository(
    Supabase.instance.client,
    ref.watch(jsonCacheProvider),
  ),
);

/// The public profile header of [userId] (null when the id is unknown).
/// Call ref.invalidate(userProfileProvider(id)) after editing or following.
final userProfileProvider = FutureProvider.autoDispose
    .family<UserProfile?, String>(
      (ref, userId) =>
          ref.watch(userProfileRepositoryProvider).fetchProfile(userId),
    );
