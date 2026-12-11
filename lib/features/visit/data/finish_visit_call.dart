import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';

/// Closes a visit through the `finish_visit` RPC with its real times:
/// [exitTime] (the user left or tapped End visit) and, for a visit recorded
/// offline, [entryTime]. Without them the server used the moment of the
/// call, so a visit synced hours later looked hours longer.
///
/// A server where `supabase/visit_times.sql` has not been run yet answers
/// PGRST202 (no function with those parameters). Then the visit is closed
/// the old way and its times are corrected afterwards (users may update
/// their own visits), so only the streak day can still be off.
Future<Map<String, dynamic>> callFinishVisit(
  SupabaseClient client, {
  required String visitId,
  required List<int> answers,
  required int quietRating,
  required DateTime exitTime,
  DateTime? entryTime,
}) async {
  final base = {
    'p_visit_id': visitId,
    'p_q1': answers[0],
    'p_q2': answers[1],
    'p_q3': answers[2],
    'p_q4': answers[3],
    'p_quiet_rating': quietRating,
  };
  final times = {
    'p_exit_time': exitTime.toUtc().toIso8601String(),
    if (entryTime != null) 'p_entry_time': entryTime.toUtc().toIso8601String(),
  };
  try {
    final res = await client.rpc('finish_visit', params: {...base, ...times});
    return Map<String, dynamic>.from(res as Map);
  } on PostgrestException catch (e) {
    if (e.code != 'PGRST202') rethrow;
    logDebug('finish_visit has no time parameters yet; run visit_times.sql');
  }

  final res = await client.rpc('finish_visit', params: base);
  try {
    await client
        .from('visits')
        .update({
          'exit_time': times['p_exit_time'],
          if (entryTime != null) 'entry_time': times['p_entry_time'],
        })
        .eq('id', visitId);
  } catch (e) {
    // The visit is closed either way; only its length stays approximate.
    logDebug('Could not correct the visit times: $e');
  }
  return Map<String, dynamic>.from(res as Map);
}
