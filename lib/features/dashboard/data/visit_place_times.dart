import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';
import '../../visit/data/visit_times_store.dart';

/// When the user arrived at and left the place of one visit, as the
/// geofence saw it. Either can be null (visit started by hand, location
/// off, the user has not left yet, or `visit_times.sql` was not run).
typedef VisitPlaceTimes = ({DateTime? arrived, DateTime? departed});

/// The server's times, or the ones still waiting on the phone.
final visitPlaceTimesProvider = FutureProvider.autoDispose
    .family<VisitPlaceTimes, String>((ref, visitId) async {
      final times = ref.read(visitTimesStoreProvider);
      final local = await times.placeTimes(visitId);
      DateTime? arrived = local?.arrived;
      DateTime? departed = local?.departed;
      try {
        final row = await Supabase.instance.client
            .from('visits')
            .select('arrived_at, departed_at')
            .eq('id', visitId)
            .maybeSingle()
            .timeout(const Duration(seconds: 8));
        DateTime? parse(Object? v) =>
            v is String ? DateTime.parse(v).toLocal() : null;
        arrived = parse(row?['arrived_at']) ?? arrived;
        departed = parse(row?['departed_at']) ?? departed;
      } catch (e) {
        // Offline, or the columns do not exist yet: the phone's copy only.
        logDebug('Visit place times not loaded: $e');
      }
      return (arrived: arrived, departed: departed);
    });
