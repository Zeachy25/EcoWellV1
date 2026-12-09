import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/utils/format.dart';
import '../../map/data/map_providers.dart';
import '../../map/domain/green_space.dart';
import '../data/community_repository.dart';
import '../domain/user_place.dart';

/// What the person picked in [showPlacePicker].
sealed class PlacePick {
  const PlacePick();
}

/// One of EcoWell's green spaces (verified, with its own page).
class PickedGreenSpace extends PlacePick {
  const PickedGreenSpace(this.space);
  final GreenSpace space;
}

/// A place people added themselves (found on Google or saved at the
/// phone's location), like Facebook's custom places. Shown with a small
/// map, not a place page.
class PickedUserPlace extends PlacePick {
  const PickedUserPlace(this.place);
  final UserPlace place;
}

/// Just a typed name, with no location (only offered when the phone's
/// location is off).
class PickedPlaceName extends PlacePick {
  const PickedPlaceName(this.name);
  final String name;
}

/// No place on this post or story.
class PickedNoPlace extends PlacePick {
  const PickedNoPlace();
}

/// Longest place name.
const kMaxPlaceNameLength = 60;

/// A place name cleaned up for saving: trimmed, inner spaces collapsed, at
/// most [kMaxPlaceNameLength] characters. Null when empty.
String? cleanPlaceName(String? raw) {
  final name = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.isEmpty) return null;
  return name.length <= kMaxPlaceNameLength
      ? name
      : name.substring(0, kMaxPlaceNameLength).trim();
}

/// "Choose a place", like Facebook's check-in: a search box with nearby
/// places under it. Typing searches EcoWell's green spaces, places people
/// added, and Google (like Google Maps), and offers "Add ... at my current
/// location" for anything not found. [allowCustom] false offers only green
/// spaces (run posts). Returns null when closed without a choice.
Future<PlacePick?> showPlacePicker(
  BuildContext context, {
  String? selectedSpaceId,
  String? selectedUserPlaceId,
  String? typedName,
  bool allowCustom = true,
}) {
  return Navigator.of(context).push<PlacePick>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ChoosePlaceScreen(
        selectedSpaceId: selectedSpaceId,
        selectedUserPlaceId: selectedUserPlaceId,
        typedName: typedName,
        allowCustom: allowCustom,
      ),
    ),
  );
}

/// A new random token for one search session (Google bills a search and
/// the chosen result together).
String _newSessionToken() {
  final r = math.Random.secure();
  return List.generate(
    32,
    (_) => r.nextInt(16).toRadixString(16),
  ).join();
}

class _ChoosePlaceScreen extends ConsumerStatefulWidget {
  const _ChoosePlaceScreen({
    required this.selectedSpaceId,
    required this.selectedUserPlaceId,
    required this.typedName,
    required this.allowCustom,
  });

  final String? selectedSpaceId;
  final String? selectedUserPlaceId;
  final String? typedName;
  final bool allowCustom;

  @override
  ConsumerState<_ChoosePlaceScreen> createState() => _ChoosePlaceScreenState();
}

class _ChoosePlaceScreenState extends ConsumerState<_ChoosePlaceScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _session = _newSessionToken();
  int _request = 0; // newest search, so a slow old one is ignored

  bool _loading = true;
  Position? _position;
  List<GreenSpace> _spaces = const [];
  List<UserPlace> _nearby = const [];

  List<PlaceSuggestion> _google = const [];
  bool _searching = false;
  bool _searchFailed = false;
  bool _saving = false;

  String get _query => _search.text.trim();

  @override
  void initState() {
    super.initState();
    _search.addListener(_onQueryChanged);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final position = await LocationService.positionIfPermitted();
    var spaces = <GreenSpace>[];
    try {
      spaces = [...await ref.read(greenSpacesProvider.future)];
    } catch (e) {
      logDebug('Could not load green spaces for the place picker: $e');
    }
    var nearby = const <UserPlace>[];
    if (position != null && widget.allowCustom) {
      nearby = await ref
          .read(communityRepositoryProvider)
          .nearbyUserPlaces(position.latitude, position.longitude);
    }
    if (position != null) {
      spaces.sort(
        (a, b) => _metres(
          position,
          a.lat,
          a.lng,
        ).compareTo(_metres(position, b.lat, b.lng)),
      );
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _position = position;
      _spaces = spaces;
      _nearby = nearby;
    });
  }

  void _onQueryChanged() {
    setState(() {}); // local lists filter at once
    _debounce?.cancel();
    if (!widget.allowCustom || _query.length < 2) {
      _request++;
      setState(() {
        _google = const [];
        _searching = false;
        _searchFailed = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), _searchGoogle);
  }

  Future<void> _searchGoogle() async {
    final query = _query;
    final request = ++_request;
    setState(() {
      _searching = true;
      _searchFailed = false;
    });
    try {
      final results = await ref
          .read(communityRepositoryProvider)
          .searchPlaces(
            query,
            lat: _position?.latitude,
            lng: _position?.longitude,
            sessionToken: _session,
          );
      if (!mounted || request != _request) return;
      setState(() {
        _google = results;
        _searching = false;
      });
    } catch (e) {
      logDebug('Place search failed: $e');
      if (!mounted || request != _request) return;
      setState(() {
        _google = const [];
        _searching = false;
        _searchFailed = true;
      });
    }
  }

  Future<void> _pickGoogle(PlaceSuggestion s) async {
    await _saveAndClose(() async {
      final repo = ref.read(communityRepositoryProvider);
      final d = await repo.placeDetails(s.placeId, sessionToken: _session);
      return repo.saveUserPlace(
        name: d.name.isEmpty ? s.name : d.name,
        lat: d.lat,
        lng: d.lng,
        googlePlaceId: s.placeId,
        address: d.address,
      );
    });
  }

  Future<void> _addHere(String name) async {
    final p = _position;
    if (p == null) return;
    await _saveAndClose(
      () => ref
          .read(communityRepositoryProvider)
          .saveUserPlace(name: name, lat: p.latitude, lng: p.longitude),
    );
  }

  Future<void> _saveAndClose(Future<UserPlace> Function() save) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final place = await save();
      if (mounted) Navigator.pop(context, PickedUserPlace(place));
    } catch (e) {
      logDebug('Could not save the place: $e');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _session = _newSessionToken(); // that session ended
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not add the place. Check your connection.'),
        ),
      );
    }
  }

  static double _metres(Position p, double lat, double lng) =>
      Geolocator.distanceBetween(p.latitude, p.longitude, lat, lng);

  String? _away(double lat, double lng) {
    final p = _position;
    return p == null ? null : '${formatDistance(_metres(p, lat, lng))} away';
  }

  bool _matches(String name) =>
      name.toLowerCase().contains(_query.toLowerCase());

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: context.eco.textSecondary,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final query = _query;
    final typing = query.isNotEmpty;
    final spaces = typing
        ? _spaces.where((s) => _matches(s.name)).toList()
        : _spaces;
    final nearby = typing
        ? _nearby.where((p) => _matches(p.name)).toList()
        : _nearby;
    final name = cleanPlaceName(query);

    return Scaffold(
      appBar: AppBar(title: const Text('Choose a place')),
      body: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: widget.allowCustom
                        ? 'Search for a place'
                        : 'Search green spaces',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: typing
                        ? IconButton(
                            tooltip: 'Clear',
                            onPressed: _search.clear,
                            icon: const Icon(Icons.close),
                          )
                        : null,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + 16,
                  ),
                  children: [
                    if (!typing)
                      ListTile(
                        leading: Icon(
                          Icons.location_off_outlined,
                          color: eco.textSecondary,
                        ),
                        title: const Text('No place'),
                        selected:
                            widget.selectedSpaceId == null &&
                            widget.selectedUserPlaceId == null &&
                            widget.typedName == null,
                        onTap: () =>
                            Navigator.pop(context, const PickedNoPlace()),
                      ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    if (spaces.isNotEmpty) ...[
                      _header('EcoWell green spaces'),
                      for (final space in spaces)
                        ListTile(
                          leading: const Icon(
                            Icons.eco,
                            color: AppColors.mintGreen,
                          ),
                          title: Text(space.name),
                          subtitle: Text(
                            [
                              space.categoryLabel,
                              ?_away(space.lat, space.lng),
                            ].join(' · '),
                          ),
                          selected: space.id == widget.selectedSpaceId,
                          onTap: () =>
                              Navigator.pop(context, PickedGreenSpace(space)),
                        ),
                    ],
                    if (nearby.isNotEmpty) ...[
                      _header('Added by people nearby'),
                      for (final place in nearby)
                        ListTile(
                          leading: const Icon(
                            Icons.person_pin_circle_outlined,
                            color: AppColors.mintGreen,
                          ),
                          title: Text(place.name),
                          subtitle: Text(
                            [
                              place.address ?? 'Added by EcoWell users',
                              ?_away(place.lat, place.lng),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected: place.id == widget.selectedUserPlaceId,
                          onTap: () =>
                              Navigator.pop(context, PickedUserPlace(place)),
                        ),
                    ],
                    if (typing && widget.allowCustom) ...[
                      _header('More places'),
                      if (_searching)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                      if (_searchFailed)
                        ListTile(
                          leading: Icon(
                            Icons.cloud_off_outlined,
                            color: eco.textSecondary,
                          ),
                          title: const Text('Search is not available'),
                          subtitle: const Text('Check your connection.'),
                        ),
                      for (final s in _google)
                        ListTile(
                          leading: Icon(
                            Icons.location_on_outlined,
                            color: eco.textSecondary,
                          ),
                          title: Text(s.name),
                          subtitle: Text(
                            [
                              if (s.address.isNotEmpty) s.address,
                              if ((s.distanceMeters ?? 0) > 0)
                                formatDistance(s.distanceMeters!),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _pickGoogle(s),
                        ),
                      if (name != null && _position != null)
                        ListTile(
                          leading: const Icon(
                            Icons.add_location_alt_outlined,
                            color: AppColors.mintGreen,
                          ),
                          title: Text('Add "$name" at my current location'),
                          subtitle: const Text(
                            "Everyone on EcoWell will see this place. Don't "
                            'add your home address.',
                          ),
                          onTap: () => _addHere(name),
                        )
                      else if (name != null)
                        // Location is off: a name only, without a location.
                        ListTile(
                          leading: Icon(
                            Icons.short_text,
                            color: eco.textSecondary,
                          ),
                          title: Text('Use "$name" as the place name'),
                          subtitle: const Text(
                            'Turn on location to add it to the map.',
                          ),
                          onTap: () =>
                              Navigator.pop(context, PickedPlaceName(name)),
                        ),
                    ],
                    if (typing &&
                        !widget.allowCustom &&
                        spaces.isEmpty &&
                        !_loading)
                      ListTile(
                        title: const Text('No green space with that name'),
                        textColor: eco.textSecondary,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (_saving)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}

