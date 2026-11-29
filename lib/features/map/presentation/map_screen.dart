import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../features/map/data/map_providers.dart';
import '../../../shared/widgets/async_ui/async_ui.dart';
import '../../../shared/widgets/background_pattern.dart';
import '../domain/green_space.dart';
import 'location_details_view.dart';
import 'map_helpers.dart';
import 'place_photo_marker.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with WidgetsBindingObserver {
  static final BitmapDescriptor _fallbackPin =
      BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);

  GoogleMapController? _controller;
  String? _selectedId;
  final Map<String, BitmapDescriptor> _categoryMarkerIcons = {};
  final Map<String, BitmapDescriptor> _photoMarkerIcons = {};
  final Set<String> _categoryMarkerLoading = {};
  final Set<String> _photoMarkerLoading = {};
  final Set<String> _photoMarkerFailed = {};
  bool _enabling = false;
  Completer<void>? _returnedFromSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

  double? _distanceTo(GreenSpace s, Position? pos) {
    if (pos == null) return null;
    return Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      s.lat,
      s.lng,
    );
  }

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

  Future<void> _focus(GreenSpace s) async {
    setState(() => _selectedId = s.id);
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
  }

  void _openDetails(GreenSpace s) {
    _focus(s);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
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

  void _refresh() {
    ref.invalidate(greenSpacesProvider);
    ref.invalidate(locationAccessProvider);
    ref.invalidate(userPositionProvider);
    if (!mounted) return;
    setState(() {
      _photoMarkerIcons.clear();
      _photoMarkerLoading.clear();
      _photoMarkerFailed.clear();
    });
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
        return 'Location services are off. Turn them on to see distances.';
      case LocationAccess.denied:
        return 'Allow EcoWell to use your location to see distances.';
      case LocationAccess.deniedForever:
        return 'Location access is turned off for EcoWell in settings.';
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
        return 'Open settings';
      case LocationAccess.denied:
        return 'Allow';
      case LocationAccess.ready:
        return 'Retry';
    }
  }

  @override
  Widget build(BuildContext context) {
    final spacesAsync = ref.watch(greenSpacesProvider);
    final posAsync = ref.watch(userPositionProvider);
    final accessAsync = ref.watch(locationAccessProvider);
    final pos = posAsync.hasValue ? posAsync.value : null;
    final access = accessAsync.value ?? LocationAccess.denied;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Map'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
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
          return _buildContent(spaces, pos, access);
        },
      ),
    );
  }

  Widget _buildContent(
    List<GreenSpace> spaces,
    Position? pos,
    LocationAccess access,
  ) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _prepareMarkerIcons(spaces),
    );
    // Nearest first when we know where the user is.
    final sorted = [...spaces];
    if (pos != null) {
      sorted.sort(
        (a, b) => _distanceTo(a, pos)!.compareTo(_distanceTo(b, pos)!),
      );
    }

    final markers = <Marker>{
      for (final s in spaces)
        Marker(
          markerId: MarkerId(s.id),
          position: LatLng(s.lat, s.lng),
          icon:
              _photoMarkerIcons[s.id] ??
              _categoryMarkerIcons[s.category ?? 'default'] ??
              _fallbackPin,
          infoWindow: InfoWindow(title: s.name),
          onTap: () => _openDetails(s),
        ),
    };

    final polygons = <Polygon>{
      for (final s in spaces)
        if (s.boundary.length >= 3)
          Polygon(
            polygonId: PolygonId(s.id),
            points: s.boundary,
            strokeWidth: s.id == _selectedId ? 4 : 2,
            strokeColor: Colors.green.shade800,
            fillColor: Colors.green.withValues(
              alpha: s.id == _selectedId ? 0.4 : 0.25,
            ),
            consumeTapEvents: true,
            onTap: () => _openDetails(s),
          ),
    };

    final first = sorted.first;

    return Column(
      children: [
        Expanded(
          flex: 5,
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(first.lat, first.lng),
              zoom: 15,
            ),
            markers: markers,
            polygons: polygons,
            myLocationEnabled: pos != null,
            myLocationButtonEnabled: pos != null,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            onMapCreated: (c) => _controller = c,
          ),
        ),
        if (pos == null)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.location_off, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _locationMessage(access, hasPosition: false),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: _enabling ? null : () => _enableLocation(access),
                  child: _enabling
                      ? const AppProgressIndicator.inline()
                      : Text(_locationActionLabel(access)),
                ),
              ],
            ),
          ),
        Expanded(
          flex: 4,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: sorted.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final s = sorted[i];
              final d = _distanceTo(s, pos);
              return ListTile(
                selected: s.id == _selectedId,
                leading: PlacePhotoAvatar(space: s),
                title: Text(s.name),
                subtitle: Text(
                  [
                    s.categoryLabel,
                    if (d != null) formatDistance(d),
                  ].join(' \u00b7 '),
                ),
                trailing: Text(quietScoreText(s)),
                onTap: () => _openDetails(s),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
