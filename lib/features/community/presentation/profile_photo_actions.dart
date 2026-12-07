import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../../shared/widgets/full_screen_image_viewer.dart';
import '../../home/data/profile_providers.dart';
import '../data/user_profile_repository.dart';
import '../domain/community_models.dart';
import '../domain/user_profile.dart';
import 'my_day_viewer.dart';

/// Facebook-style taps on a profile's picture and cover.
///
/// Your own profile: a menu (View My Day, See, Choose from gallery, Take a
/// photo, Remove). Someone else's: their My Day if they have one (the ring),
/// otherwise the photo in full view.
class ProfilePhotoActions {
  ProfilePhotoActions(this.context, this.ref, {required this.onChanged});

  final BuildContext context;
  final WidgetRef ref;

  /// Called after a photo was changed or removed.
  final VoidCallback onChanged;

  UserProfileRepository get _repo => ref.read(userProfileRepositoryProvider);

  /// Tap on the profile picture.
  Future<void> avatarTapped(
    UserProfile profile, {
    required bool isMe,
    MyDayStory? story,
  }) async {
    final url = profile.avatarUrl;
    final hasPhoto = url != null && url.isNotEmpty;

    if (!isMe) {
      if (story != null) return _openMyDay(story);
      if (hasPhoto) return _view(url, 'avatar_${profile.id}');
      return;
    }

    final choice = await _menu('Profile picture', [
      if (story != null)
        const _Choice('myday', Icons.play_circle_outline, 'View My Day'),
      if (hasPhoto)
        const _Choice('see', Icons.visibility_outlined, 'See profile picture'),
      const _Choice('gallery', Icons.photo_library_outlined, 'Choose from gallery'),
      const _Choice('camera', Icons.photo_camera_outlined, 'Take a photo'),
      if (hasPhoto)
        const _Choice(
          'remove',
          Icons.delete_outline,
          'Remove profile picture',
          danger: true,
        ),
    ]);
    if (!context.mounted) return;
    switch (choice) {
      case 'myday':
        if (story != null) await _openMyDay(story);
      case 'see':
        if (hasPhoto) await _view(url, 'avatar_${profile.id}');
      case 'gallery':
        await _change(ProfilePhotoKind.avatar, ImageSource.gallery, url);
      case 'camera':
        await _change(ProfilePhotoKind.avatar, ImageSource.camera, url);
      case 'remove':
        await _remove(ProfilePhotoKind.avatar, url);
    }
  }

  /// Tap on the cover photo itself: full view, when there is one.
  Future<void> coverTapped(UserProfile profile) async {
    final url = profile.coverUrl;
    if (url == null || url.isEmpty) return;
    await _view(url, 'cover_${profile.id}');
  }

  /// The camera button on your own cover.
  Future<void> coverMenu(UserProfile profile) async {
    final url = profile.coverUrl;
    final hasPhoto = url != null && url.isNotEmpty;
    final choice = await _menu('Cover photo', [
      if (hasPhoto)
        const _Choice('see', Icons.visibility_outlined, 'See cover photo'),
      const _Choice(
        'gallery',
        Icons.photo_library_outlined,
        'Upload new cover photo',
      ),
      const _Choice('camera', Icons.photo_camera_outlined, 'Take a photo'),
      if (hasPhoto)
        const _Choice(
          'remove',
          Icons.delete_outline,
          'Remove cover photo',
          danger: true,
        ),
    ]);
    if (!context.mounted) return;
    switch (choice) {
      case 'see':
        if (hasPhoto) await _view(url, 'cover_${profile.id}');
      case 'gallery':
        await _change(ProfilePhotoKind.cover, ImageSource.gallery, url);
      case 'camera':
        await _change(ProfilePhotoKind.cover, ImageSource.camera, url);
      case 'remove':
        await _remove(ProfilePhotoKind.cover, url);
    }
  }

  // ---- helpers -------------------------------------------------------------

  Future<void> _view(String url, String heroPrefix) async {
    await Navigator.of(context, rootNavigator: true).push(
      FullScreenImageViewer.route(
        imageUrls: [url],
        initialIndex: 0,
        heroTagPrefix: heroPrefix,
      ),
    );
  }

  Future<void> _openMyDay(MyDayStory story) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MyDayViewer(stories: [story]),
      ),
    );
    onChanged(); // seen state may have changed
  }

  Future<void> _change(
    ProfilePhotoKind kind,
    ImageSource source,
    String? oldUrl,
  ) async {
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: kind == ProfilePhotoKind.cover ? 2000 : 1400,
        imageQuality: 80,
      );
    } catch (e) {
      logDebug('Photo pick error: $e');
      _message('Could not open the photos. Check the app permissions.');
      return;
    }
    if (picked == null || !context.mounted) return;
    final file = picked;
    final label = kind == ProfilePhotoKind.avatar
        ? 'profile picture'
        : 'cover photo';
    await _busy('Saving your $label…', () async {
      await _repo.setPhoto(kind, file, oldUrl: oldUrl);
    }, failAction: 'save your $label');
  }

  Future<void> _remove(ProfilePhotoKind kind, String? oldUrl) async {
    final label = kind == ProfilePhotoKind.avatar
        ? 'profile picture'
        : 'cover photo';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove your $label?'),
        content: Text(
          kind == ProfilePhotoKind.avatar
              ? 'Your profile will show your first letter instead.'
              : 'Your profile will show the green cover instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _busy('Removing…', () async {
      await _repo.removePhoto(kind, oldUrl: oldUrl);
    }, failAction: 'remove your $label');
  }

  /// Runs [work] behind a small "Saving…" dialog, then refreshes the
  /// profile here and on Home.
  Future<void> _busy(
    String text,
    Future<void> Function() work, {
    required String failAction,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
      ),
    );
    try {
      await work();
      ref.invalidate(profileProvider);
      onChanged();
    } catch (e) {
      logDebug('Profile photo error: $e');
      if (navigator.canPop()) navigator.pop();
      _message(friendlyError(e, action: failAction));
      return;
    }
    if (navigator.canPop()) navigator.pop();
  }

  void _message(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<String?> _menu(String title, List<_Choice> choices) {
    return showEcoSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) {
        final error = Theme.of(ctx).colorScheme.error;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
              ),
              for (final c in choices)
                ListTile(
                  leading: Icon(c.icon, color: c.danger ? error : null),
                  title: Text(
                    c.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: c.danger ? error : null,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, c.id),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _Choice {
  const _Choice(this.id, this.icon, this.label, {this.danger = false});

  final String id;
  final IconData icon;
  final String label;
  final bool danger;
}
