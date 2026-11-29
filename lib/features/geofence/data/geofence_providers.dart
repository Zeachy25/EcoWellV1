import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../map/data/map_providers.dart';
import 'geofence_service.dart';

final geofenceServiceProvider = Provider<GeofenceService>((ref) {
  final service = GeofenceService(
    loadSpaces: () => ref.read(greenSpacesProvider.future),
  );
  // Use a newer places list as soon as the app loads one (pull to refresh,
  // back online), besides the service's own hourly refresh.
  ref.listen(greenSpacesProvider, (_, next) {
    final spaces = next.value;
    if (spaces != null && service.isRunning) service.updateSpaces(spaces);
  });
  ref.onDispose(service.dispose);
  return service;
});
