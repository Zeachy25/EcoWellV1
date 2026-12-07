import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/friendly_error.dart';
import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/domain/run_models.dart';
import '../../runs/domain/run_route.dart';
import '../../runs/presentation/run_route_preview.dart';
import '../../visit/domain/stress_band.dart';
import '../../weather/data/weather_providers.dart';
import '../data/community_repository.dart';
import '../domain/post_attachment.dart';

/// What the user wrote and picked, handed to [CommunityPostComposer.onSubmit].
class CommunityPostDraft {
  const CommunityPostDraft({
    required this.caption,
    required this.photos,
    this.attachment,
    this.place,
    this.hideRouteEnds = true,
  });

  final String caption;
  final List<XFile> photos;
  final PostAttachment? attachment;

  /// Required without an attachment, optional for a run, and ignored for a
  /// visit (the visit has its own place).
  final GreenSpace? place;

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
  bool _hideRouteEnds = true;
  bool _posting = false;

  /// For "Attach a recent activity" (+ button only).
  List<VisitAttachment> _recentVisits = const [];

  @override
  void initState() {
    super.initState();
    _attachment = widget.initialAttachment;
    // A plain post needs a place: start with the nearest one.
    if (_attachment == null) unawaited(_chooseNearestPlace());
    if (!widget.lockAttachment) unawaited(_loadRecentVisits());
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _chooseNearestPlace() async {
    try {
      final spaces = await ref.read(greenSpacesProvider.future);
      if (spaces.isEmpty || !mounted) return;
      final Position? position = await ref.read(weatherPositionProvider.future);
      var best = spaces.first;
      if (position != null) {
        double distance(GreenSpace s) => Geolocator.distanceBetween(
          position.latitude,
          position.longitude,
          s.lat,
          s.lng,
        );
        best = spaces.reduce((a, b) => distance(a) <= distance(b) ? a : b);
      }
      if (mounted && _place == null && _attachment is! RunAttachment) {
        setState(() => _place = best);
      }
    } catch (e) {
      logDebug('Default place error: $e');
    }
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
      final picked = await _picker.pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );
      if (picked.isEmpty || !mounted) return;
      setState(() => _photos.addAll(picked.take(room)));
    } catch (e) {
      logDebug('Gallery error: $e');
      _message('Could not open your photos.');
    }
  }

  Future<void> _takePhoto() async {
    if (_photos.length >= widget.maxPhotos) return;
    try {
      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );
      if (shot == null || !mounted) return;
      setState(() => _photos.add(shot));
    } catch (e) {
      logDebug('Camera error: $e');
      _message('Could not open the camera.');
    }
  }

  Future<void> _pickPlace() async {
    final List<GreenSpace> spaces;
    try {
      spaces = await ref.read(greenSpacesProvider.future);
    } catch (e) {
      _message('Could not load places. Check your connection.');
      return;
    }
    if (!mounted) return;
    final chosen = await showEcoSheet<GreenSpace>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final space in spaces)
                ListTile(
                  leading: const Icon(Icons.eco, color: AppColors.mintGreen),
                  title: Text(space.name),
                  subtitle: Text(space.categoryLabel),
                  selected: space.id == _place?.id,
                  onTap: () => Navigator.pop(ctx, space),
                ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _place = chosen);
  }

  void _attach(PostAttachment? attachment) {
    setState(() {
      _attachment = attachment;
      // A run's place is optional and starts empty.
      if (attachment is RunAttachment) _place = null;
    });
    if (attachment == null && _place == null) unawaited(_chooseNearestPlace());
  }

  Future<void> _submit() async {
    final attachment = _attachment;
    if (attachment == null && _photos.isEmpty) {
      _message('Add at least one photo, or attach a visit or run.');
      return;
    }
    if (attachment == null && _place == null) {
      _message('Choose a place.');
      return;
    }
    final canSubmit = widget.canSubmit;
    if (canSubmit != null && !await canSubmit()) return;
    if (!mounted) return;

    setState(() => _posting = true);
    try {
      await widget.onSubmit(
        CommunityPostDraft(
          caption: _caption.text,
          photos: List.unmodifiable(_photos),
          attachment: attachment,
          place: attachment is VisitAttachment ? null : _place,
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
      'Your name, profile picture, photos, and caption will be visible to '
          'other EcoWell users. Please do not post photos of people without '
          'their permission.',
  };

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final attachment = _attachment;
    final canAddMore = _photos.length < widget.maxPhotos;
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
                                : () => setState(() => _photos.removeAt(i)),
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

          // ---- place (a visit brings its own) ------------------------------
          if (attachment is! VisitAttachment) ...[
            const SizedBox(height: 8),
            Text(
              attachment is RunAttachment ? 'Green space (optional)' : 'Place',
              style: sectionStyle,
            ),
            const SizedBox(height: 8),
            _PlaceRow(
              place: _place,
              optional: attachment is RunAttachment,
              onPick: _posting ? null : _pickPlace,
              onClear: _posting ? null : () => setState(() => _place = null),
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
    required this.place,
    required this.optional,
    required this.onPick,
    required this.onClear,
  });

  final GreenSpace? place;
  final bool optional;
  final VoidCallback? onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final p = place;
    return _Card(
      child: InkWell(
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                const Icon(Icons.location_on, color: AppColors.mintGreen),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    p?.name ??
                        (optional ? 'Add a green space' : 'Choose a place'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: p == null ? eco.textSecondary : eco.textPrimary,
                    ),
                  ),
                ),
                if (optional && p != null)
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
