// ignore_for_file: unused_element_parameter

import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/services/location_hub.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/keyboard.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/barangay_lookup.dart';
import '../../map/domain/green_space.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/domain/run_models.dart';
import '../../runs/domain/run_route.dart';
import '../../runs/presentation/run_route_preview.dart';
import '../../visit/domain/stress_band.dart';
import '../data/community_repository.dart';
import '../data/photo_location.dart';
import '../domain/place_rating.dart';
import '../domain/post_attachment.dart';
import '../domain/user_place.dart';
import 'place_picker_sheet.dart';
import 'place_rating_card.dart';
import 'post_photo_picker_screen.dart';
import 'user_place_map_sheet.dart';

/// What the user wrote and picked, handed to [CommunityPostComposer.onSubmit].
class CommunityPostDraft {
  const CommunityPostDraft({
    required this.caption,
    required this.photos,
    this.attachment,
    this.place,
    this.placeLabel,
    this.userPlace,
    this.placeRating,
    this.hideRouteEnds = true,
  });

  final String caption;
  final List<XFile> photos;
  final PostAttachment? attachment;

  /// Optional, and ignored for a visit (the visit has its own place).
  final GreenSpace? place;

  /// A typed name with no pin (plain posts only), when no [place] was
  /// picked.
  final String? placeLabel;

  /// A place people added themselves, with a pin (plain posts only).
  final UserPlace? userPlace;

  /// The user's answers about [userPlace], when it is not a registered
  /// green space (null when skipped).
  final PlaceRatingDraft? placeRating;

  /// For a run: cut the first and last 200 m off the shared route.
  final bool hideRouteEnds;
}

/// A message the composer shows as it is (not the generic "could not
/// share" one).
class ShareException implements Exception {
  const ShareException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// "Share a moment": photos, caption, place, and optionally one visit or
/// run. Opened with an [initialAttachment] by the share buttons after a
/// visit or run (then [lockAttachment] hides the recent-activity list), or
/// empty by the + button, where the user can attach a recent activity.
class CommunityPostComposer extends ConsumerStatefulWidget {
  const CommunityPostComposer({
    super.key,
    required this.submitLabel,
    required this.maxPhotos,
    required this.onSubmit,
    this.initialAttachment,
    this.lockAttachment = false,
    this.canSubmit,
  });

  /// Checked before posting (Consent A); false stops quietly.
  final Future<bool> Function()? canSubmit;

  final String submitLabel;
  final int maxPhotos;
  final Future<void> Function(CommunityPostDraft draft) onSubmit;
  final PostAttachment? initialAttachment;
  final bool lockAttachment;

  @override
  ConsumerState<CommunityPostComposer> createState() =>
      _CommunityPostComposerState();
}

class _CommunityPostComposerState extends ConsumerState<CommunityPostComposer> {
  final _picker = ImagePicker();
  final _caption = TextEditingController();
  final List<XFile> _photos = [];

  PostAttachment? _attachment;
  GreenSpace? _place;
  String? _placeLabel; // a typed name with no pin
  UserPlace? _userPlace; // a place people added, with a pin
  bool _hideRouteEnds = true;
  bool _posting = false;

  /// A location read from a photo that is not a green space. Saved as a
  /// user place (with its pin) when the post is shared.
  PhotoAtAddress? _photoAddress;

  /// Shown under the place when it came from a photo, e.g. "From your
  /// photo · taken 2d ago". Null when the user picked the place.
  String? _locationNote;

  /// The user chose or removed the location by hand: photos no longer
  /// change it for this post.
  bool _locationManual = false;

  /// What the photo location turned into (for the card's label), while the
  /// location still comes from a photo.
  PhotoPlace? _autoPlace;

  /// The photo the location came from (its path), so removing that photo
  /// also removes its location.
  String? _locationSourcePath;

  /// The answers on the rating card and the place they are about
  /// ([_ratingKey]). They only count while that is still the place.
  PlaceRating? _rating;
  String? _ratedKey;

  /// Where each photo was taken, by file path (null = no location).
  final Map<String, PhotoSpot?> _photoSpots = {};

  /// Newest location lookup, so a slow older one is ignored.
  int _locateRun = 0;

  /// The camera photo whose location is being found, and how accurate the
  /// best GPS fix is so far (meters).
  String? _locatingPath;
  double? _locatingAccuracy;

  /// GPS started when the camera opens, so it has a good fix by the time
  /// the photo is taken.
  LocationLease? _gps;
  Position? _bestFix;

  /// For "Attach a recent activity" (+ button only).
  List<VisitAttachment> _recentVisits = const [];

  @override
  void initState() {
    super.initState();
    _attachment = widget.initialAttachment;
    // The place is optional and starts empty: nothing is tagged by accident.
    if (!widget.lockAttachment) unawaited(_loadRecentVisits());
  }

  @override
  void dispose() {
    _stopGps();
    _caption.dispose();
    super.dispose();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _loadRecentVisits() async {
    try {
      final visits = await ref
          .read(communityRepositoryProvider)
          .recentVisits(limit: 5);
      if (mounted) setState(() => _recentVisits = visits);
    } catch (e) {
      // Offline: runs (stored on the phone) can still be attached.
      logDebug('Recent visits error: $e');
    }
  }

  Future<void> _pickFromGallery() async {
    final room = widget.maxPhotos - _photos.length;
    if (room <= 0) return;
    try {
      if (Platform.isAndroid) {
        // EcoWell's own picker: Android's system picker removes photo
        // locations, this one keeps them (media location access).
        final picked = await Navigator.of(context).push<List<PickedPostPhoto>>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => PostPhotoPickerScreen(maxPhotos: room),
          ),
        );
        if (picked == null || picked.isEmpty || !mounted) return;
        setState(() {
          for (final p in picked.take(room)) {
            _photos.add(p.file);
            _photoSpots[p.file.path] = p.spot;
          }
        });
      } else {
        // iOS: the system picker keeps the location when the user leaves
        // Options › Location on. Originals, not resized: resizing can drop
        // it. The upload resizes and removes location data from the file.
        final picked = await _picker.pickMultiImage();
        if (picked.isEmpty || !mounted) return;
        final added = picked.take(room).toList();
        setState(() => _photos.addAll(added));
        for (final f in added) {
          _photoSpots[f.path] = await readPhotoSpot(f);
        }
        if (!mounted) return;
        setState(() {});
      }
      await _fillFromPhotos();
      if (_canAutoLocate &&
          !_hasLocation &&
          _photos.isNotEmpty &&
          _photos.every((p) => _photoSpots[p.path] == null)) {
        _message('No location is saved in this photo. You can add it below.');
      }
    } catch (e) {
      logDebug('Gallery error: $e');
      _message('Could not open your photos.');
    }
  }

  Future<void> _takePhoto() async {
    if (_photos.length >= widget.maxPhotos) return;
    await _explainLocationOnce();
    if (!mounted) return;
    // Start GPS now: by the time the photo is taken it has a better fix.
    await _startGps();
    try {
      final shot = await _picker.pickImage(source: ImageSource.camera);
      if (shot == null || !mounted) {
        _stopGps();
        return;
      }
      setState(() => _photos.add(shot));
      unawaited(_locateFromCamera(shot));
    } catch (e) {
      _stopGps();
      logDebug('Camera error: $e');
      _message('Could not open the camera.');
    }
  }

  /// Removes a photo. If the location came from it, the location goes too,
  /// and the next photo that has one is used instead.
  void _removePhoto(int i) {
    final removed = _photos[i];
    setState(() {
      _photos.removeAt(i);
      _photoSpots.remove(removed.path);
      if (_locatingPath == removed.path) {
        _locateRun++;
        _locatingPath = null;
        _locatingAccuracy = null;
        _stopGps();
      }
      if (!_locationManual && _locationSourcePath == removed.path) {
        _locateRun++;
        _clearLocation();
      }
    });
    unawaited(_fillFromPhotos());
  }

  Future<void> _pickPlace() async {
    final pick = await showPlacePicker(
      context,
      selectedSpaceId: _place?.id,
      selectedUserPlaceId: _userPlace?.id,
      typedName: _placeLabel,
      // A run post can only be tagged with a listed green space.
      allowCustom: _attachment is! RunAttachment,
    );
    if (pick == null || !mounted) return;
    setState(() {
      _place = null;
      _userPlace = null;
      _placeLabel = null;
      _photoAddress = null;
      _locationNote = null;
      _autoPlace = null;
      _locationSourcePath = null;
      // Choosing (or removing) a place by hand wins over photo locations.
      _locationManual = true;
      _locateRun++;
      _locatingPath = null;
      _stopGps();
      switch (pick) {
        case PickedGreenSpace(:final space):
          _place = space;
        case PickedUserPlace(:final place):
          _userPlace = place;
        case PickedPlaceName(:final name):
          _placeLabel = name;
        case PickedNoPlace():
          break;
      }
    });
  }

  /// True when photos may set the post's location: not chosen or removed
  /// by hand, and not a visit (it has its own place).
  bool get _canAutoLocate =>
      !_locationManual && _attachment is! VisitAttachment;

  /// The pin of a location that is not picked as a green space, with a key
  /// that changes when the place does. Null without a pin (no location, or
  /// only a typed name).
  ({String key, double lat, double lng})? get _unlistedPin {
    if (_place != null) return null;
    if (_userPlace case final p?) return (key: p.id, lat: p.lat, lng: p.lng);
    if (_photoAddress?.spot case final s?) {
      return (key: '${s.lat},${s.lng}', lat: s.lat, lng: s.lng);
    }
    return null;
  }

  /// The place the rating card asks about, or null when the card is hidden:
  /// a plain photo post with a pin that is not inside a registered green
  /// space. It does not matter if the pin came from the photo, the camera
  /// or the user. While the green spaces are not loaded it stays hidden,
  /// since the app cannot tell yet.
  String? _ratingKey(List<GreenSpace>? spaces) {
    final pin = _unlistedPin;
    if (pin == null || spaces == null) return null;
    if (_attachment != null || _photos.isEmpty) return null;
    if (greenSpaceAt(pin.lat, pin.lng, spaces) != null) return null;
    return pin.key;
  }

  /// The answers to send with the post, or null.
  PlaceRatingDraft? _ratingDraft() {
    final rating = _rating;
    final key = _ratingKey(ref.read(greenSpacesProvider).value);
    if (rating == null || key == null || key != _ratedKey) return null;
    final spot = _autoPlace?.spot;
    return PlaceRatingDraft(
      rating: rating,
      source: spot == null
          ? LocationSource.manual
          : spot.fromCamera
          ? LocationSource.camera
          : LocationSource.photo,
      lat: spot?.lat,
      lng: spot?.lng,
    );
  }

  bool get _hasLocation =>
      _place != null || _userPlace != null || _placeLabel != null;

  void _clearLocation() {
    _place = null;
    _userPlace = null;
    _placeLabel = null;
    _photoAddress = null;
    _locationNote = null;
    _autoPlace = null;
    _locationSourcePath = null;
  }

  /// Gallery photos: when the post has no location yet, use the first photo
  /// (in the post's order) that has one.
  Future<void> _fillFromPhotos() async {
    if (!_canAutoLocate || _hasLocation || _locatingPath != null) return;
    for (final photo in _photos) {
      final spot = _photoSpots[photo.path];
      if (spot != null) {
        await _applySpot(spot, photo.path, ++_locateRun);
        return;
      }
    }
  }

  /// Takes its GPS from the [LocationHub], like the geofence, directions
  /// and Quick Run. Opening a second position stream here would get the
  /// geofence's one, which sends nothing while the phone stays still.
  Future<void> _startGps() async {
    _stopGps();
    _bestFix = null;
    if (await LocationService.accessStatus() != LocationAccess.ready) return;
    if (!mounted) return;
    _gps = LocationHub.instance.acquire(
      const LocationDemand(
        accuracy: LocationAccuracy.best,
        interval: Duration(seconds: 1),
      ),
      _onFix,
      onError: (e) => logDebug('Post GPS error: $e'),
    );
  }

  void _onFix(Position p) {
    // Android may first send an old position (where the phone was before).
    // It can look very accurate, but it is not where the photo was taken.
    if (DateTime.now().difference(p.timestamp).inSeconds > 60) return;
    final best = _bestFix;
    if (best == null ||
        p.accuracy <= best.accuracy ||
        // Moved on since the best fix: the newer one is the right place.
        p.timestamp.difference(best.timestamp).inSeconds > 15) {
      _bestFix = p;
    }
    if (mounted && _locatingPath != null) {
      setState(() => _locatingAccuracy = _bestFix?.accuracy);
    }
  }

  void _stopGps() {
    _gps?.release();
    _gps = null;
  }

  /// In-app camera: use the phone's location. Waits (up to 20 s) for a fix
  /// within 20 m, then uses the best one if it is within 100 m, else the
  /// location the camera app saved in the photo. Each new camera photo
  /// updates the location unless the user chose it by hand.
  Future<void> _locateFromCamera(XFile shot) async {
    if (!_canAutoLocate) {
      _stopGps();
      return;
    }
    final run = ++_locateRun;
    setState(() {
      _locatingPath = shot.path;
      _locatingAccuracy = _bestFix?.accuracy;
    });
    // Location may have been turned on while the camera was open.
    if (_gps == null) await _startGps();
    // Android slows the GPS down while the camera app is in front, so also
    // ask for one fresh fix now that EcoWell is back.
    unawaited(
      LocationService.freshPositionIfPermitted().then((p) {
        if (p != null && mounted && run == _locateRun) _onFix(p);
      }),
    );
    if (_gps != null) {
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(deadline)) {
        final best = _bestFix;
        if (best != null && best.accuracy <= 20) break;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (!mounted || run != _locateRun) return;
      }
    }
    final fix = _bestFix;
    _stopGps();
    var spot = fix == null || fix.accuracy > 100
        ? null
        : PhotoSpot(
            lat: fix.latitude,
            lng: fix.longitude,
            fromCamera: true,
            takenAt: DateTime.now(),
            accuracy: fix.accuracy,
          );
    spot ??= await readPhotoSpot(shot);
    if (!mounted || run != _locateRun) return;
    setState(() {
      _locatingPath = null;
      _locatingAccuracy = null;
    });
    if (spot == null) {
      if (!_hasLocation) await _explainNoFix(fix);
      return;
    }
    _photoSpots[shot.path] = spot;
    await _applySpot(spot, shot.path, run);
  }

  /// Says why the camera photo has no location, with a button when the
  /// user can fix it.
  Future<void> _explainNoFix(Position? fix) async {
    final access = await LocationService.accessStatus();
    if (!mounted) return;
    if (access != LocationAccess.ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            access == LocationAccess.serviceOff
                ? 'Your phone\u2019s location is off, so the photo has no '
                      'location.'
                : 'EcoWell is not allowed to use your location, so the photo '
                      'has no location.',
          ),
          action: SnackBarAction(
            label: access == LocationAccess.serviceOff ? 'Turn on' : 'Allow',
            onPressed: () => unawaited(LocationService.requestOrOpenSettings()),
          ),
        ),
      );
      return;
    }
    _message(
      fix == null
          ? 'No GPS signal here. Add the location below, or try again '
                'outdoors.'
          : 'GPS is only accurate to ${fix.accuracy.round()} m here. Add the '
                'location below, or try again outdoors.',
    );
  }

  /// Turns a spot into the post's location: a green space when inside one,
  /// else a place people already saved there, else the spot's address.
  Future<void> _applySpot(PhotoSpot spot, String sourcePath, int run) async {
    try {
      final spaces = await ref.read(greenSpacesProvider.future);
      final result = await resolvePhotoPlace(spot, spaces);
      // A run post can only be tagged with a listed green space.
      if (result is PhotoAtAddress && _attachment is RunAttachment) return;
      UserPlace? saved;
      if (result is PhotoAtAddress) saved = await _savedPlaceNear(spot);
      if (!mounted || run != _locateRun || !_canAutoLocate) return;
      if (!_photos.any((p) => p.path == sourcePath)) return;
      setState(() {
        _clearLocation();
        _autoPlace = result;
        _locationSourcePath = sourcePath;
        _locationNote = _noteFor(spot, sourcePath);
        switch (result) {
          case PhotoInGreenSpace(:final space):
            _place = space;
          case PhotoAtAddress(:final name) when saved == null:
            _photoAddress = result;
            _placeLabel = cleanPlaceName(name) ?? 'Photo location';
          case PhotoAtAddress():
            _userPlace = saved;
        }
      });
    } catch (e) {
      logDebug('Photo location error: $e');
      if (!_hasLocation) {
        _message('Could not look up the photo\u2019s location. Add it below.');
      }
    }
  }

  /// A place people already saved within 30 m, so the same spot is not
  /// added twice. One with a wrong or less exact name is skipped.
  Future<UserPlace?> _savedPlaceNear(PhotoSpot spot) async {
    final near = await ref
        .read(communityRepositoryProvider)
        .nearbyUserPlaces(spot.lat, spot.lng);
    for (final p in near) {
      final d = Geolocator.distanceBetween(spot.lat, spot.lng, p.lat, p.lng);
      if (d <= 30 && !isPoorPlaceName(p.name, spot.lat, spot.lng)) {
        return p;
      }
    }
    return null;
  }

  /// The small label on the location card, or null for none (a place that
  /// was already saved there needs no label).
  String? get _locationChip {
    final auto = _autoPlace;
    if (auto is PhotoInGreenSpace) return 'Inside a green space';
    if (auto is PhotoAtAddress) {
      return _userPlace != null
          ? null
          : 'Not registered yet · new place';
    }
    if (_place != null) return 'Green space';
    if (_userPlace != null) return 'Place';
    return 'Name only';
  }

  /// Corrects the name of a location that came from a photo. The pin stays;
  /// a wrong name saved before is not used for this post.
  Future<void> _editPlaceName() async {
    final spot = _autoPlace?.spot;
    final current = _userPlace?.name ?? _placeLabel ?? '';
    if (spot == null || _place != null) return;
    final typed = await showDialog<String>(
      context: context,
      builder: (_) => _PlaceNameDialog(initial: current),
    );
    final name = cleanPlaceName(typed);
    if (name == null || name == current || !mounted) return;
    if (!identical(_autoPlace?.spot, spot)) return; // changed meanwhile
    final oldKey = _unlistedPin?.key;
    setState(() {
      // The old address may name the wrong area too, so it is left out.
      final place = PhotoAtAddress(spot, name: name);
      _userPlace = null;
      _photoAddress = place;
      _autoPlace = place;
      _placeLabel = name;
      // Same spot, so the answers on the rating card still count.
      if (_rating != null && _ratedKey == oldKey) {
        _ratedKey = _unlistedPin?.key;
      }
    });
  }

  /// Shows the pin, so the user can check that the spot itself is right.
  void _showPin() {
    final pin = _unlistedPin;
    if (pin == null) return;
    unawaited(
      showUserPlaceMap(
        context,
        UserPlace(
          id: pin.key,
          name: _userPlace?.name ?? _placeLabel ?? 'Photo location',
          lat: pin.lat,
          lng: pin.lng,
          address: _locationSubtitle,
        ),
      ),
    );
  }

  String? get _locationSubtitle {
    final place = _place;
    if (place != null) return place.address ?? 'Green space · EcoWell place';
    return _userPlace?.address ?? _photoAddress?.address;
  }

  String _noteFor(PhotoSpot spot, String sourcePath) {
    if (spot.fromCamera) {
      final acc = spot.accuracy;
      return acc == null
          ? 'From your location when you took the photo.'
          : 'From your location when you took the photo · accurate to '
                '${acc.round()} m.';
    }
    final i = _photos.indexWhere((p) => p.path == sourcePath);
    final which = i < 0 ? 'your photo' : 'Photo ${i + 1}';
    final taken = spot.takenAt;
    return taken == null
        ? 'From $which.'
        : 'From $which · taken ${timeAgo(taken)}.';
  }

  /// Before the first in-app photo: explain once why EcoWell asks for
  /// location, then let the phone ask. Skipped when location is already
  /// allowed, or blocked in Settings (the phone would not ask again).
  Future<void> _explainLocationOnce() async {
    if (await LocationService.accessStatus() != LocationAccess.denied) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    const key = 'photo_location_explained';
    if (prefs.getBool(key) ?? false) return;
    await prefs.setBool(key, true);
    if (!mounted) return;
    final allow = await showEcoSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PhotoLocationExplainer(),
    );
    if (allow == true) await LocationService.ensurePermission();
  }

  void _attach(PostAttachment? attachment) {
    setState(() {
      _attachment = attachment;
      // A run's place starts empty, and only a listed green space fits.
      if (attachment is RunAttachment) _clearLocation();
    });
  }

  /// Waiting for the keyboard (a second tap on the button is ignored).
  bool _finishingTyping = false;

  Future<void> _submit() async {
    // The keyboard may still hold the last word of the caption.
    if (_finishingTyping) return;
    _finishingTyping = true;
    try {
      await finishTyping();
    } finally {
      _finishingTyping = false;
    }
    if (!mounted) return;
    final attachment = _attachment;
    if (attachment == null && _photos.isEmpty) {
      _message('Add at least one photo, or attach a visit or run.');
      return;
    }
    final canSubmit = widget.canSubmit;
    if (canSubmit != null && !await canSubmit()) return;
    if (!mounted) return;

    final rating = _ratingDraft();
    setState(() => _posting = true);
    try {
      var userPlace = _userPlace;
      var placeLabel = _placeLabel;
      final spot = _photoAddress;
      if (attachment == null && spot != null && userPlace == null) {
        // The photo's location becomes a place with a pin, shared like
        // "Add this place" in Choose a place.
        try {
          userPlace = await ref
              .read(communityRepositoryProvider)
              .saveUserPlace(
                name: placeLabel ?? spot.name,
                lat: spot.spot.lat,
                lng: spot.spot.lng,
                address: spot.address,
              );
          placeLabel = null;
        } catch (e) {
          // A rating needs the place: say it failed instead of losing it.
          if (rating != null) rethrow;
          // Still post, with the name only.
          logDebug('Could not save the photo location: $e');
        }
      }
      if (!mounted) return;
      await widget.onSubmit(
        CommunityPostDraft(
          caption: _caption.text,
          photos: List.unmodifiable(_photos),
          attachment: attachment,
          place: attachment is VisitAttachment ? null : _place,
          placeLabel: attachment == null ? placeLabel : null,
          userPlace: attachment == null ? userPlace : null,
          placeRating: rating,
          hideRouteEnds: _hideRouteEnds,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ShareException catch (e) {
      _message(e.message);
    } catch (e) {
      logDebug('Create community content error: $e');
      _message(friendlyError(e, action: 'share'));
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  String get _title => switch (_attachment) {
    RunAttachment(:final run) when widget.lockAttachment =>
      run.type == RunActivityType.walk ? 'Share your walk' : 'Share your run',
    VisitAttachment() when widget.lockAttachment => 'Share your visit',
    _ => 'Share a moment',
  };

  String get _captionHint => switch (_attachment) {
    RunAttachment(:final run) =>
      'How did your ${run.type.label.toLowerCase()} feel?',
    VisitAttachment() => 'How did this place make you feel?',
    null => 'What made this moment special?',
  };

  String get _privacyText => switch (_attachment) {
    RunAttachment() =>
      'Your name, photos, caption, route and run numbers will be visible '
          'to other EcoWell users.',
    VisitAttachment() =>
      'Your name, photos, caption, visit time, stress change and quiet '
          'rating will be visible to other EcoWell users. Your check-in '
          'answers are not.',
    null =>
      'Your name, profile picture, photos, caption, and location will be '
          'visible to other EcoWell users. Popular photo spots may be '
          'recommended to others; ratings are shown as totals only. Please '
          'do not post photos of people without their permission.',
  };

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final attachment = _attachment;
    final canAddMore = _photos.length < widget.maxPhotos;
    final ratingKey = _ratingKey(ref.watch(greenSpacesProvider).value);
    final sectionStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      color: eco.textSecondary,
    );

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            8 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: FilledButton(
            onPressed: _posting ? null : _submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            child: _posting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(widget.submitLabel),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---- the attached visit or run ---------------------------------
          if (attachment is RunAttachment) ...[
            _RunCard(run: attachment.run, hideEnds: _hideRouteEnds),
            const SizedBox(height: 12),
            _SwitchCard(
              title: 'Hide start and finish',
              subtitle:
                  'The first and last 200 m are not shown, so places like '
                  'your home stay private.',
              value: _hideRouteEnds,
              onChanged: _posting
                  ? null
                  : (v) => setState(() => _hideRouteEnds = v),
            ),
            const SizedBox(height: 20),
          ] else if (attachment is VisitAttachment) ...[
            _VisitCard(visit: attachment),
            const SizedBox(height: 20),
          ],

          // ---- photos ----------------------------------------------------
          Text(
            attachment == null
                ? 'Photos (${_photos.length}/${widget.maxPhotos})'
                : 'Photos (optional)',
            style: sectionStyle,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 96,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < _photos.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.file(
                            File(_photos[i].path),
                            width: 96,
                            height: 96,
                            fit: BoxFit.cover,
                          ),
                        ),
                        if (_photoSpots[_photos[i].path] != null)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: AppColors.primaryGreen,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.location_on,
                                size: 14,
                                color: Colors.white,
                                semanticLabel: 'Has a location',
                              ),
                            ),
                          ),
                        Positioned(
                          top: 2,
                          right: 2,
                          child: IconButton(
                            tooltip: 'Remove photo',
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                              minimumSize: const Size(28, 28),
                            ),
                            onPressed: _posting
                                ? null
                                : () => _removePhoto(i),
                            icon: const Icon(
                              Icons.close,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (canAddMore) ...[
                  _AddTile(
                    icon: Icons.photo_camera_outlined,
                    label: 'Camera',
                    onTap: _posting ? null : _takePhoto,
                  ),
                  const SizedBox(width: 8),
                  _AddTile(
                    icon: Icons.photo_library_outlined,
                    label: 'Gallery',
                    onTap: _posting ? null : _pickFromGallery,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ---- rating: only at a place that is not registered -------------
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: ratingKey == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: PlaceRatingCard(
                      rating: ratingKey == _ratedKey ? _rating : null,
                      enabled: !_posting,
                      onChanged: (r) => setState(() {
                        _rating = r;
                        _ratedKey = ratingKey;
                      }),
                    ),
                  ),
          ),

          // ---- caption ---------------------------------------------------
          Text('Caption', style: sectionStyle),
          const SizedBox(height: 8),
          TextField(
            controller: _caption,
            maxLength: 500,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: _captionHint),
          ),

          // ---- location (a visit brings its own) ---------------------------
          if (attachment is! VisitAttachment) ...[
            const SizedBox(height: 8),
            Text(
              attachment is RunAttachment
                  ? 'Green space (optional)'
                  : 'Location (optional)',
              style: sectionStyle,
            ),
            const SizedBox(height: 8),
            if (_locatingPath != null)
              _LocatingRow(accuracy: _locatingAccuracy)
            else if (_hasLocation)
              _LocationCard(
                chip: _locationChip,
                title: _place?.name ?? _userPlace?.name ?? _placeLabel ?? '',
                subtitle: _locationSubtitle,
                onSeeMap: _unlistedPin == null ? null : _showPin,
                onEditName: _place == null && _autoPlace != null && !_posting
                    ? _editPlaceName
                    : null,
                onChange: _posting ? null : _pickPlace,
                onRemove: _posting
                    ? null
                    : () => setState(() {
                        _clearLocation();
                        _locationManual = true;
                        _locateRun++;
                      }),
              )
            else
              _PlaceRow(
                name: null,
                typed: false,
                onPick: _posting ? null : _pickPlace,
                onClear: null,
              ),
            const SizedBox(height: 6),
            Text(
              _locationNote != null
                  ? '$_locationNote Location data inside the image file is '
                        'removed before upload.'
                  : _hasLocation || _locatingPath != null
                  ? ''
                  : 'Added automatically when your photo has a location.',
              style: TextStyle(fontSize: 12, color: eco.textSecondary),
            ),
          ],

          // ---- attach a recent activity (+ button) --------------------------
          if (!widget.lockAttachment) ...[
            const SizedBox(height: 20),
            Text('Attach a recent activity (optional)', style: sectionStyle),
            const SizedBox(height: 8),
            _RecentActivities(
              visits: _recentVisits,
              selected: attachment,
              enabled: !_posting,
              onSelect: _attach,
            ),
          ],

          const SizedBox(height: 16),
          Text(
            _privacyText,
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ---- pieces -------------------------------------------------------------------

class _RunCard extends StatelessWidget {
  const _RunCard({required this.run, required this.hideEnds});

  final RunRecord run;
  final bool hideEnds;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final route = shareableRoute(
      [for (final p in run.path) p.latLng],
      hideEnds: hideEnds,
    );
    final pace = run.avgPaceSecondsPerKm;
    final stats = [
      '${formatKm(run.distanceMeters)} km',
      formatTimer(run.durationSeconds),
      pace == null ? '– /km' : '${formatPace(pace)} /km',
    ].join(' · ');
    return _Card(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 170,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RunRoutePreview(route: route, hiddenEnds: hideEnds),
                  if (hideEnds && route.isNotEmpty)
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: _MapTag(
                        icon: Icons.visibility_off_outlined,
                        text: 'Start and finish hidden',
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: eco.mintLight,
                  child: Icon(run.type.icon, size: 18, color: eco.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        run.displayTitle,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                      Text(
                        stats,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: eco.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitCard extends ConsumerWidget {
  const _VisitCard({required this.visit});

  final VisitAttachment visit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = context.eco;
    // The visit screens pass the place; a visit picked from the list is
    // looked up so its photo can show.
    final place =
        visit.place ??
        ref
            .watch(greenSpacesProvider)
            .whenOrNull(
              data: (spaces) {
                for (final s in spaces) {
                  if (s.id == visit.placeId) return s;
                }
                return null;
              },
            );
    final name = place?.name ?? visit.displayPlaceName;
    final photo = place?.photoUrl?.trim() ?? '';
    final r = visit.reduction;
    final change = r > 0
        ? 'stress $r ${r == 1 ? 'point' : 'points'} lower'
        : r < 0
        ? 'stress ${-r} ${r == -1 ? 'point' : 'points'} higher'
        : 'no change in stress';
    final band = StressBand.of(r);

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 130,
            width: double.infinity,
            child: photo.isEmpty
                ? ColoredBox(
                    color: eco.mintLight,
                    child: Icon(Icons.park_outlined, size: 40, color: eco.accent),
                  )
                : CachedNetworkImage(
                    imageUrl: photo,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => ColoredBox(color: eco.mintLight),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.place_outlined, size: 17, color: eco.accent),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: eco.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatShortDate(visit.entryTime)} · '
                  '${formatDuration(visit.minutes * 60.0)} · $change',
                  style: TextStyle(fontSize: 13, color: eco.textSecondary),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: eco.mintLight,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    band.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: eco.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.name,
    required this.typed,
    required this.onPick,
    required this.onClear,
    this.note,
  });

  /// Where the place came from, when it was filled in from a photo.
  final String? note;

  /// The picked green space or typed place, null when none.
  final String? name;

  /// [name] was typed (not one of EcoWell's green spaces).
  final bool typed;
  final VoidCallback? onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final n = name;
    return _Card(
      child: InkWell(
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Icon(
                  typed ? Icons.edit_location_alt_outlined : Icons.location_on,
                  color: AppColors.mintGreen,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n ?? 'Add location',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: n == null
                              ? eco.textSecondary
                              : eco.textPrimary,
                        ),
                      ),
                      if (n != null && note != null)
                        Text(
                          note!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: eco.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (n != null)
                  IconButton(
                    tooltip: 'Remove place',
                    onPressed: onClear,
                    icon: const Icon(Icons.close),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.expand_more),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The post's location: label, name, where it is, Change and remove.
class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.chip,
    required this.title,
    required this.subtitle,
    required this.onChange,
    required this.onRemove,
    this.onSeeMap,
    this.onEditName,
  });

  final String? chip;
  final String title;
  final String? subtitle;
  final VoidCallback? onChange;
  final VoidCallback? onRemove;

  /// Shows the pin on a map; null for a green space or a name without a pin.
  final VoidCallback? onSeeMap;

  /// Corrects the name; null when the user picked the place.
  final VoidCallback? onEditName;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final sub = subtitle;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.mintGreen, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: eco.mintLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.location_on,
                  color: AppColors.primaryGreen,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (chip case final label?) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: eco.mintLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: eco.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: eco.textPrimary,
                      ),
                    ),
                    if (sub != null && sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: eco.textSecondary,
                        ),
                      ),
                    ],
                    if (onSeeMap != null)
                      InkWell(
                        onTap: onSeeMap,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            'See on map',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: eco.accent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove location',
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (onEditName != null) ...[
                Expanded(child: _button(eco, 'Edit name', onEditName)),
                const SizedBox(width: 8),
              ],
              Expanded(child: _button(eco, 'Change location', onChange)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _button(EcoColors eco, String label, VoidCallback? onTap) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: eco.accent,
        side: BorderSide(color: eco.cardBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// "Edit place name" for a location that came from a photo.
class _PlaceNameDialog extends StatefulWidget {
  const _PlaceNameDialog({required this.initial});

  final String initial;

  @override
  State<_PlaceNameDialog> createState() => _PlaceNameDialogState();
}

class _PlaceNameDialogState extends State<_PlaceNameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit place name'),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: kMaxPlaceNameLength,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          helperText: 'Other users will see this name. Do not add your home '
              'address.',
          helperMaxLines: 2,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// "Getting your location…" while the camera photo's GPS fix improves.
class _LocatingRow extends StatelessWidget {
  const _LocatingRow({required this.accuracy});

  /// Best accuracy so far in meters, null before the first fix.
  final double? accuracy;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final acc = accuracy;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: eco.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: eco.cardBorder),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              acc == null
                  ? 'Getting your location…'
                  : 'Getting your location… accurate to ${acc.round()} m',
              style: TextStyle(color: eco.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The last visits (from the server) and runs (from the phone), newest
/// first, plus "No activity". Picking one attaches it to the post.
class _RecentActivities extends ConsumerWidget {
  const _RecentActivities({
    required this.visits,
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final List<VisitAttachment> visits;
  final PostAttachment? selected;
  final bool enabled;
  final ValueChanged<PostAttachment?> onSelect;

  bool _isSelected(PostAttachment item) => switch ((item, selected)) {
    (VisitAttachment a, VisitAttachment b) => a.visitId == b.visitId,
    (RunAttachment a, RunAttachment b) => a.run.id == b.run.id,
    _ => false,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runs = ref.watch(runHistoryProvider).value ?? const <RunRecord>[];
    final spaces = ref.watch(greenSpacesProvider).value ?? const [];
    String placeName(String id) {
      for (final s in spaces) {
        if (s.id == id) return s.name;
      }
      return 'Green space';
    }

    final items =
        <(DateTime, PostAttachment)>[
            for (final v in visits) (v.entryTime, v),
            for (final r in runs.take(5)) (r.startedAt, RunAttachment(r)),
          ]
          ..sort((a, b) => b.$1.compareTo(a.$1));

    final eco = context.eco;
    Widget option({
      required bool isSelected,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isSelected ? eco.mintLight : eco.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isSelected ? eco.accent : eco.textTertiary,
                ),
                const SizedBox(width: 10),
                CircleAvatar(
                  radius: 17,
                  backgroundColor: eco.background,
                  child: Icon(icon, size: 17, color: eco.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: eco.textPrimary,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: eco.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Column(
      children: [
        for (final (_, item) in items.take(5))
          switch (item) {
            VisitAttachment v => option(
              isSelected: _isSelected(v),
              icon: Icons.place_outlined,
              title: 'Visit · ${placeName(v.placeId)}',
              subtitle:
                  '${formatShortDate(v.entryTime)} ${formatTime(v.entryTime)}'
                  ' · ${formatDuration(v.minutes * 60.0)}',
              onTap: () => onSelect(
                VisitAttachment(
                  visitId: v.visitId,
                  placeId: v.placeId,
                  entryTime: v.entryTime,
                  minutes: v.minutes,
                  reduction: v.reduction,
                  placeName: placeName(v.placeId),
                ),
              ),
            ),
            RunAttachment(:final run) => option(
              isSelected: _isSelected(item),
              icon: run.type.icon,
              title: run.displayTitle,
              subtitle:
                  '${formatShortDate(run.startedAt)} · '
                  '${formatKm(run.distanceMeters)} km · '
                  '${formatTimer(run.durationSeconds)}',
              onTap: () => onSelect(item),
            ),
          },
        option(
          isSelected: selected == null,
          icon: Icons.photo_outlined,
          title: 'No activity',
          subtitle: 'Post the photos only',
          onTap: () => onSelect(null),
        ),
      ],
    );
  }
}

class _SwitchCard extends StatelessWidget {
  const _SwitchCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(subtitle),
      ),
    );
  }
}

class _MapTag extends StatelessWidget {
  const _MapTag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xD90F2A1E),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = EdgeInsets.zero});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    return Material(
      color: eco.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: eco.cardBorder),
        ),
        child: child,
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: context.eco.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.eco.cardBorder),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: context.eco.greenInkSoft, size: 28),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// Screen 3 of the photo location design: shown once, before the first
/// in-app photo, when location is not allowed yet. Returns true for
/// Continue (the phone then asks), false or null for Not now.
class _PhotoLocationExplainer extends StatelessWidget {
  const _PhotoLocationExplainer();

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    Widget row(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: eco.mintLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: AppColors.primaryGreen),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: eco.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: eco.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Add location to your posts',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: eco.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'EcoWell gets the location from the photos you upload or take '
              'and adds it to your post. You can see and change it before '
              'you post.',
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: eco.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            row(
              Icons.photo_camera_outlined,
              'Camera',
              'To take photos inside EcoWell.',
            ),
            row(
              Icons.location_on_outlined,
              'Location, while using the app',
              'Collects your location when you take a photo with EcoWell’s '
                  'camera. Never in the background.',
            ),
            row(
              Icons.photo_library_outlined,
              'Photo location, when you upload a photo',
              'Reads the location saved in the photo. Turn on “Include '
                  'location” in the photo picker.',
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: eco.mintLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'The location is saved with your post. You can remove it '
                'before posting, and it is taken out of the image file '
                'itself.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: eco.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Continue'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
              child: const Text('Not now, post without location'),
            ),
          ],
        ),
      ),
    );
  }
}
