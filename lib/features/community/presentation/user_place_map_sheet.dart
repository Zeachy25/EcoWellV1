import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/eco_colors.dart';
import '../../../shared/widgets/eco_sheet.dart';
import '../domain/user_place.dart';

/// A place people added themselves, opened from a post: a small map with
/// its pin and Directions (in Google Maps). It has no place page: it is not
/// one of EcoWell's verified green spaces.
Future<void> showUserPlaceMap(BuildContext context, UserPlace place) {
  return showEcoSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _UserPlaceMap(place: place),
  );
}

/// Walking directions to a place with a pin, in Google Maps.
Future<void> openUserPlaceDirections(
  BuildContext context,
  double lat,
  double lng,
) async {
  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lng',
    'travelmode': 'walking',
  });
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (e) {
    logDebug('Could not open directions: $e');
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Could not open directions.')),
  );
}

class _UserPlaceMap extends StatelessWidget {
  const _UserPlaceMap({required this.place});

  final UserPlace place;

  @override
  Widget build(BuildContext context) {
    final eco = context.eco;
    final pin = LatLng(place.lat, place.lng);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            place.name,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: eco.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          if (place.address case final address?) ...[
            Text(
              address,
              style: TextStyle(fontSize: 13.5, color: eco.textPrimary),
            ),
            const SizedBox(height: 2),
          ],
          Text(
            'Added by EcoWell users · not a verified green space',
            style: TextStyle(fontSize: 12.5, color: eco.textSecondary),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 220,
              child: GoogleMap(
                initialCameraPosition: CameraPosition(target: pin, zoom: 16.5),
                markers: {
                  Marker(markerId: const MarkerId('place'), position: pin),
                },
                liteModeEnabled: true,
                mapToolbarEnabled: false,
                zoomControlsEnabled: false,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () =>
                openUserPlaceDirections(context, place.lat, place.lng),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              minimumSize: const Size.fromHeight(48),
            ),
            icon: const Icon(Icons.directions_walk),
            label: const Text('Directions'),
          ),
        ],
      ),
    );
  }
}
