import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../map/domain/green_space.dart';
import '../data/community_repository.dart';
import '../domain/community_models.dart';
import '../domain/user_place.dart';
import 'place_picker_sheet.dart';

class CommunityPostDetailsValue {
  const CommunityPostDetailsValue({
    required this.place,
    required this.visit,
    required this.includeVisit,
    this.placeLabel,
    this.userPlace,
  });

  /// One of EcoWell's green spaces, or null.
  final GreenSpace? place;

  /// A typed name with no pin, when [place] is null.
  final String? placeLabel;

  /// A place people added themselves, with a pin.
  final UserPlace? userPlace;

  /// What the story shows as its place, or null for no place.
  String? get placeName => place?.name ?? userPlace?.name ?? placeLabel;

  final VisitStats? visit;
  final bool includeVisit;

  String? get visitId => includeVisit ? visit?.visitId : null;
  int? get visitMinutes => includeVisit ? visit?.minutes : null;
  int? get stressReduction => includeVisit ? visit?.reduction : null;
}

/// Shared place and visit selection for regular posts and My Day stories.
class CommunityPostDetails extends ConsumerStatefulWidget {
  const CommunityPostDetails({
    super.key,
    required this.onChanged,
    this.compact = false,
  });

  final ValueChanged<CommunityPostDetailsValue> onChanged;
  final bool compact;

  @override
  ConsumerState<CommunityPostDetails> createState() =>
      _CommunityPostDetailsState();
}

class _CommunityPostDetailsState extends ConsumerState<CommunityPostDetails> {
  GreenSpace? _place;
  String? _placeLabel; // a typed name with no pin
  UserPlace? _userPlace; // a place people added, with a pin
  VisitStats? _visit;
  bool _includeVisit = false;
  int _placeRequest = 0;

  // The place is optional and starts empty, so nothing is tagged by
  // accident (and photos of places EcoWell does not list can be shared).

  void _notifyChanged() {
    widget.onChanged(
      CommunityPostDetailsValue(
        place: _place,
        placeLabel: _place == null ? _placeLabel : null,
        userPlace: _place == null ? _userPlace : null,
        visit: _visit,
        includeVisit: _includeVisit,
      ),
    );
  }

  Future<void> _selectPlace(GreenSpace place) async {
    final request = ++_placeRequest;
    setState(() {
      _place = place;
      _placeLabel = null;
      _userPlace = null;
      _visit = null;
      _includeVisit = false;
    });
    _notifyChanged();
    try {
      final visit = await ref
          .read(communityRepositoryProvider)
          .latestVisitAt(place.id);
      if (!mounted || request != _placeRequest) return;
      setState(() {
        _visit = visit;
        _includeVisit = visit != null;
      });
      _notifyChanged();
    } catch (e) {
      // Sharing still works without visit stats.
      logDebug('Could not load visit stats for the post: $e');
    }
  }

  Future<void> _pickPlace() async {
    final pick = await showPlacePicker(
      context,
      selectedSpaceId: _place?.id,
      selectedUserPlaceId: _userPlace?.id,
      typedName: _placeLabel,
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case PickedGreenSpace(:final space):
        await _selectPlace(space);
      case PickedUserPlace(:final place):
        _clearPlace(userPlace: place);
      case PickedPlaceName(:final name):
        _clearPlace(label: name);
      case PickedNoPlace():
        _clearPlace();
    }
  }

  void _clearPlace({String? label, UserPlace? userPlace}) {
    _placeRequest++; // ignore a visit still loading for the old place
    setState(() {
      _place = null;
      _placeLabel = label;
      _userPlace = userPlace;
      _visit = null;
      _includeVisit = false;
    });
    _notifyChanged();
  }

  String _visitDescription(VisitStats visit) {
    final score = visit.reduction > 0
        ? 'stress score down ${visit.reduction}'
        : visit.reduction < 0
        ? 'stress score up ${-visit.reduction}'
        : 'stress score unchanged';
    return '${formatDuration(visit.minutes * 60.0)} · $score';
  }

  @override
  Widget build(BuildContext context) {
    final placeName = _place?.name ?? _userPlace?.name ?? _placeLabel;
    final visit = _visit;
    if (widget.compact) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            avatar: const Icon(Icons.location_on_outlined, size: 18),
            label: Text(
              placeName == null
                  ? 'Add a place (optional)'
                  : 'Location: $placeName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: _pickPlace,
          ),
          if (visit != null)
            FilterChip(
              avatar: const Icon(Icons.self_improvement_outlined, size: 18),
              label: const Text('Visit details'),
              selected: _includeVisit,
              onSelected: (value) {
                setState(() => _includeVisit = value);
                _notifyChanged();
              },
              tooltip: _visitDescription(visit),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Place (optional)',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: _pickPlace,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.eco.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.eco.cardBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on, color: AppColors.mintGreen),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    placeName ?? 'Add a place',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.expand_more),
              ],
            ),
          ),
        ),
        if (visit != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _includeVisit,
            onChanged: (value) {
              setState(() => _includeVisit = value);
              _notifyChanged();
            },
            title: const Text('Include my visit'),
            subtitle: Text(_visitDescription(visit)),
          ),
      ],
    );
  }
}
