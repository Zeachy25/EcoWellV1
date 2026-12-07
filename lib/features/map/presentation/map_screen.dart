import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../core/theme/status_bar.dart';
import '../../../core/utils/format.dart';
import '../../../features/map/data/map_providers.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../../../shared/widgets/place_search_field.dart';
import '../../reviews/domain/place_review.dart';
import '../domain/green_space.dart';
import '../domain/place_search.dart';
import 'location_details_view.dart';
import 'map_helpers.dart';
import 'place_photo_marker.dart';

part 'map_place_views.dart';

/// The Map tab, AllTrails-style:
///
/// * a full-screen map of the green spaces (boundaries + photo pins);
/// * the shared place search and category filter chips on top;
/// * a swipeable card carousel at the bottom: swiping a card moves the map
///   to that place, tapping a pin brings its card up, tapping a card opens
///   the place details;
/// * a "List" button that swaps the map for a full list with big photo
///   cards (same search and filter), and a "Map" button to go back.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with WidgetsBindingObserver {
  static final BitmapDescriptor _fallbackPin =
      BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);

  /// Height of the card carousel; the map keeps its centre above it.
  static const double _carouselHeight = 228;

  GoogleMapController? _controller;
  String? _selectedId;
  final Map<String, BitmapDescriptor> _categoryMarkerIcons = {};
  final Map<String, BitmapDescriptor> _photoMarkerIcons = {};
  final Set<String> _categoryMarkerLoading = {};
  final Set<String> _photoMarkerLoading = {};
  final Set<String> _photoMarkerFailed = {};
  bool _enabling = false;
  Completer<void>? _returnedFromSettings;

  // Search, filter and view.
  final ValueNotifier<String> _query = ValueNotifier<String>('');
  String? _category;
  bool _showList = false;
  MapType _mapType = MapType.normal;

  final PageController _pager = PageController(viewportFraction: 0.84);

  /// True while the carousel is moved by code (pin tap, new results), so
  /// its page changes do not move the camera a second time.
  bool _pagingByCode = false;

  /// Moves the camera to fit the new results once typing pauses.
  Timer? _fitDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _query.addListener(_onFilterChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _query
      ..removeListener(_onFilterChanged)
      ..dispose();
    _fitDebounce?.cancel();
    _pager.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final completer = _returnedFromSettings;
    if (completer != null && !completer.isCompleted) {
      Timer(const Duration(seconds: 1), completer.complete);
    }
    Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      ref.invalidate(locationAccessProvider);
      ref.invalidate(userPositionProvider);
    });
  }

  // ---- data helpers --------------------------------------------------------

  double? _distanceTo(GreenSpace s, Position? pos) {
    if (pos == null) return null;
    return Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      s.lat,
      s.lng,
    );
  }

  /// All places, nearest first when the position is known.
  List<GreenSpace> _sorted(List<GreenSpace> spaces, Position? pos) {
    final sorted = [...spaces];
    if (pos != null) {
      sorted.sort(
        (a, b) => _distanceTo(a, pos)!.compareTo(_distanceTo(b, pos)!),
      );
    }
    return sorted;
  }

  /// What the search box and the chips currently let through.
  List<GreenSpace> _results(List<GreenSpace> spaces, Position? pos) =>
      filterPlaces(
        _sorted(spaces, pos),
        query: _query.value,
        category: _category,
      );

  List<GreenSpace> _currentResults() {
    final spaces = ref.read(greenSpacesProvider).value ?? const [];
    return _results(spaces, ref.read(userPositionProvider).value);
  }

  // ---- search / filter -----------------------------------------------------

  void _setCategory(String? category) {
    if (category == _category) return;
    setState(() => _category = category);
    _onFilterChanged();
  }

  void _clearFilters() {
    _query.value = '';
    _setCategory(null);
  }

  /// New results: select the first one, rewind the carousel and, after a
  /// short pause (typing), fit the map to all results.
  void _onFilterChanged() {
    if (!mounted) return;
    final results = _currentResults();
    setState(() => _selectedId = results.isEmpty ? null : results.first.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pager.hasClients && results.isNotEmpty) {
        _pagingByCode = true;
        _pager.jumpToPage(0);
        _pagingByCode = false;
      }
    });

    _fitDebounce?.cancel();
    _fitDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted) _fitTo(_currentResults());
    });
  }

  // ---- map camera ------------------------------------------------------------

  Future<void> _fitTo(List<GreenSpace> places) async {
    final c = _controller;
    if (c == null || places.isEmpty) return;
    if (places.length == 1) return _focus(places.first, moveCarousel: false);

    var south = places.first.lat, north = south;
    var west = places.first.lng, east = west;
    for (final p in places) {
      final b = p.bounds;
      if (b.southwest.latitude < south) south = b.southwest.latitude;
      if (b.northeast.latitude > north) north = b.northeast.latitude;
      if (b.southwest.longitude < west) west = b.southwest.longitude;
      if (b.northeast.longitude > east) east = b.northeast.longitude;
    }
    try {
      await c.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(south, west),
            northeast: LatLng(north, east),
          ),
          56,
        ),
      );
    } catch (e) {
      logDebug('Map fit error: $e');
    }
  }

  /// Selects [s] and moves the map to it. With [moveCarousel], the
  /// carousel also scrolls to its card (used for pin taps).
  Future<void> _focus(GreenSpace s, {bool moveCarousel = true}) async {
    setState(() => _selectedId = s.id);

    if (moveCarousel && _pager.hasClients) {
      final index = _currentResults().indexWhere((r) => r.id == s.id);
      if (index >= 0 && index != _pager.page?.round()) {
        _pagingByCode = true;
        await _pager.animateToPage(
          index,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
        _pagingByCode = false;
      }
    }

    final c = _controller;
    if (c == null) return;
    try {
      await c.animateCamera(CameraUpdate.newLatLngBounds(s.bounds, 80));
    } catch (_) {
      // Bounds fail before the map has a size; fall back to a centre zoom.
      await c.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(s.lat, s.lng), 17),
      );
    }
    try {
      await c.showMarkerInfoWindow(MarkerId(s.id));
    } catch (_) {
      // The marker may not be on the map yet.
    }
  }

  void _onCardSwiped(int index, List<GreenSpace> results) {
    if (_pagingByCode || index < 0 || index >= results.length) return;
    _focus(results[index], moveCarousel: false);
  }

  Future<void> _goToMe(Position? pos) async {
    final c = _controller;
    if (c == null || pos == null) return;
    await c.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 16),
    );
  }

  // ---- markers -------------------------------------------------------------

  void _prepareMarkerIcons(List<GreenSpace> spaces) {
    if (!mounted) return;
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

    for (final s in spaces) {
      final categoryKey = s.category ?? 'default';
      if (!_categoryMarkerIcons.containsKey(categoryKey) &&
          !_categoryMarkerLoading.contains(categoryKey)) {
        _categoryMarkerLoading.add(categoryKey);
        buildCategoryMarkerIcon(
              categoryIcon(s.category),
              devicePixelRatio: devicePixelRatio,
            )
            .then((icon) {
              if (!mounted) return;
              setState(() => _categoryMarkerIcons[categoryKey] = icon);
            })
            .catchError((Object e) {
              logDebug('Category marker icon error: $e');
            })
            .whenComplete(() {
              _categoryMarkerLoading.remove(categoryKey);
            });
      }

      final url = placePhotoUrl(s);
      if (url == null ||
          _photoMarkerIcons.containsKey(s.id) ||
          _photoMarkerLoading.contains(s.id) ||
          _photoMarkerFailed.contains(s.id)) {
        continue;
      }
      _photoMarkerLoading.add(s.id);
      loadPhotoMarkerIcon(url, devicePixelRatio: devicePixelRatio)
          .then((icon) {
            if (!mounted) return;
            if (icon == null) {
              setState(() => _photoMarkerFailed.add(s.id));
              return;
            }
            setState(() => _photoMarkerIcons[s.id] = icon);
          })
          .catchError((Object e) {
            logDebug('Place marker icon error: $e');
            if (mounted) setState(() => _photoMarkerFailed.add(s.id));
          })
          .whenComplete(() {
            _photoMarkerLoading.remove(s.id);
          });
    }
  }

  // ---- details, refresh, location -----------------------------------------

  void _openDetails(GreenSpace s) {
    if (!_showList) _focus(s);
    showEcoSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.eco.background,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (context, scrollController) => OrganicBackgroundCircles(
          child: LocationDetailsView(
            space: s,
            scrollController: scrollController,
          ),
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    ref.invalidate(greenSpacesProvider);
    ref.invalidate(locationAccessProvider);
    ref.invalidate(userPositionProvider);
    if (!mounted) return;
    setState(() {
      _photoMarkerIcons.clear();
      _photoMarkerLoading.clear();
      _photoMarkerFailed.clear();
    });
    try {
      await ref.read(greenSpacesProvider.future);
    } catch (_) {
      // The error view shows it.
    }
  }

  Future<void> _enableLocation(LocationAccess status) async {
    if (_enabling) return;
    setState(() => _enabling = true);
    final waitsForSettings =
        status == LocationAccess.serviceOff ||
        status == LocationAccess.deniedForever;
    final completer = waitsForSettings
        ? (_returnedFromSettings = Completer<void>())
        : null;
    try {
      await LocationService.requestOrOpenSettings();
      if (completer != null) {
        await completer.future.timeout(
          const Duration(minutes: 2),
          onTimeout: () {},
        );
      }
      if (!mounted) return;
      ref.invalidate(locationAccessProvider);
      ref.invalidate(userPositionProvider);
      final access = await ref.read(locationAccessProvider.future);
      final position = await ref.read(userPositionProvider.future);
      if (!mounted) return;
      if (access != LocationAccess.ready || position == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_locationMessage(access, hasPosition: false))),
        );
      }
    } finally {
      if (mounted) setState(() => _enabling = false);
    }
  }

  String _locationMessage(LocationAccess access, {required bool hasPosition}) {
    switch (access) {
      case LocationAccess.serviceOff:
        return 'Location is off. Turn it on to see distances.';
      case LocationAccess.denied:
        return 'Allow location to see how far each place is.';
      case LocationAccess.deniedForever:
        return 'Location is turned off for EcoWell in settings.';
      case LocationAccess.ready:
        return hasPosition
            ? ''
            : 'Could not get a GPS fix. Try again outdoors.';
    }
  }

  String _locationActionLabel(LocationAccess access) {
    switch (access) {
      case LocationAccess.serviceOff:
      case LocationAccess.deniedForever:
        return 'Settings';
      case LocationAccess.denied:
        return 'Allow';
      case LocationAccess.ready:
        return 'Retry';
    }
  }

  /// Switches between map and list. The map widget is rebuilt when it
  /// comes back, so the old controller is dropped here.
  void _toggleView() {
    setState(() {
      _showList = !_showList;
      if (_showList) _controller = null;
    });
  }

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final spacesAsync = ref.watch(greenSpacesProvider);
    final posAsync = ref.watch(userPositionProvider);
    final accessAsync = ref.watch(locationAccessProvider);
    final pos = posAsync.hasValue ? posAsync.value : null;
    final access = accessAsync.value ?? LocationAccess.denied;

    return StatusBarStyle(
      darkBackground: false,
      child: Scaffold(
        backgroundColor: context.eco.background,
        body: spacesAsync.when(
          loading: () => const MapLoadingView(),
          error: (e, _) {
            logDebug('Green spaces error: $e');
            return _MessageView(
              icon: Icons.cloud_off,
              message:
                  'Could not load green spaces. '
                  'Check your connection and try again.',
              actionLabel: 'Try again',
              onAction: _refresh,
            );
          },
          data: (spaces) {
            if (spaces.isEmpty) {
              return const _MessageView(
                icon: Icons.park_outlined,
                message: 'No green spaces have been added yet.',
              );
            }
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _prepareMarkerIcons(spaces),
            );
            final results = _results(spaces, pos);
            // The first card counts as selected until the user picks one.
            final selectedId = results.any((s) => s.id == _selectedId)
                ? _selectedId
                : (results.isEmpty ? null : results.first.id);

            final header = _SearchHeader(
              query: _query,
              categories: placeCategories(spaces),
              selectedCategory: _category,
              onCategory: _setCategory,
              showList: _showList,
              onToggleView: _toggleView,
              onLight: !_showList,
              locationBanner: pos == null
                  ? _LocationBanner(
                      message: _locationMessage(access, hasPosition: false),
                      actionLabel: _locationActionLabel(access),
                      busy: _enabling,
                      onAction: () => _enableLocation(access),
                    )
                  : null,
            );

            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _showList
                  ? _ListBody(
                      key: const ValueKey('list'),
                      header: header,
                      results: results,
                      distanceOf: (s) => _distanceTo(s, pos),
                      onOpen: _openDetails,
                      onRefresh: _refresh,
                      onClearFilters: _clearFilters,
                      onShowMap: _toggleView,
                      query: _query.value,
                    )
                  : _mapBody(
                      spaces: spaces,
                      results: results,
                      selectedId: selectedId,
                      pos: pos,
                      header: header,
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _mapBody({
    required List<GreenSpace> spaces,
    required List<GreenSpace> results,
    required String? selectedId,
    required Position? pos,
    required Widget header,
  }) {
    final visible = {for (final s in results) s.id};

    final markers = <Marker>{
      for (final s in spaces)
        if (visible.contains(s.id))
          Marker(
            markerId: MarkerId(s.id),
            position: LatLng(s.lat, s.lng),
            zIndexInt: s.id == selectedId ? 2 : 1,
            icon:
                _photoMarkerIcons[s.id] ??
                _categoryMarkerIcons[s.category ?? 'default'] ??
                _fallbackPin,
            infoWindow: InfoWindow(title: s.name, onTap: () => _openDetails(s)),
            onTap: () => _focus(s),
          ),
    };

    final polygons = <Polygon>{
      for (final s in spaces)
        if (visible.contains(s.id) && s.boundary.length >= 3)
          Polygon(
            polygonId: PolygonId(s.id),
            points: s.boundary,
            strokeWidth: s.id == selectedId ? 4 : 2,
            strokeColor: s.id == selectedId
                ? AppColors.primaryGreen
                : AppColors.jade,
            fillColor: AppColors.jade.withValues(
              alpha: s.id == selectedId ? 0.40 : 0.22,
            ),
            consumeTapEvents: true,
            onTap: () => _focus(s),
          ),
    };

    final first = results.isNotEmpty ? results.first : spaces.first;
    final topInset = MediaQuery.paddingOf(context).top;

    return Stack(
      key: const ValueKey('map'),
      children: [
        Positioned.fill(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(first.lat, first.lng),
              zoom: 15,
            ),
            mapType: _mapType,
            markers: markers,
            polygons: polygons,
            myLocationEnabled: pos != null,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            // Keeps focused places clear of the header and the cards.
            padding: EdgeInsets.only(
              top: topInset + 120,
              bottom: results.isEmpty ? 0 : _carouselHeight + 12,
            ),
            onMapCreated: (c) {
              _controller = c;
              if (selectedId != null) {
                final s = results.firstWhere((r) => r.id == selectedId);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _focus(s, moveCarousel: false),
                );
              }
            },
          ),
        ),
        Positioned(left: 0, right: 0, top: 0, child: header),
        Positioned(
          right: 16,
          bottom: (results.isEmpty ? 24 : _carouselHeight + 24),
          child: _MapButtons(
            mapType: _mapType,
            onMapType: (t) => setState(() => _mapType = t),
            onMyLocation: pos == null ? null : () => _goToMe(pos),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          height: results.isEmpty ? null : _carouselHeight,
          child: results.isEmpty
              ? Center(
                  child: _NoResultsCard(
                    query: _query.value,
                    onClear: _clearFilters,
                  ),
                )
              : PageView.builder(
                  controller: _pager,
                  itemCount: results.length,
                  onPageChanged: (i) => _onCardSwiped(i, results),
                  itemBuilder: (context, i) {
                    final s = results[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: _CarouselCard(
                        space: s,
                        distance: _distanceTo(s, pos),
                        selected: s.id == selectedId,
                        onTap: () => _openDetails(s),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
