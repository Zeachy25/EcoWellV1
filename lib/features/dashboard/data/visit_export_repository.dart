import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/visit_summary_pdf.dart';

/// Loads the signed-in user's finished visits for the PDF summary (FR-13).
class VisitExportRepository {
  VisitExportRepository(this._client);

  final SupabaseClient _client;

  /// Finished visits since [from] (all of them when null), oldest first.
  Future<List<VisitExportRow>> finishedVisits({DateTime? from}) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const [];

    // Filter by user explicitly: do not rely on how the view is set up.
    var query = _client
        .from('visit_summaries')
        .select(
          'visit_id, place_id, entry_time, exit_time, pre_score, post_score',
        )
        .eq('user_id', uid)
        .eq('status', 'completed')
        .not('post_score', 'is', null);
    if (from != null) {
      query = query.gte('entry_time', from.toUtc().toIso8601String());
    }
    final visits = (await query.order('entry_time')) as List<dynamic>;
    if (visits.isEmpty) return const [];

    final placeIds = {for (final v in visits) v['place_id'] as String};
    final visitIds = [for (final v in visits) v['visit_id'] as String];
    final places =
        (await _client
                .from('green_spaces')
                .select('id, name')
                .inFilter('id', placeIds.toList()))
            as List<dynamic>;
    final ratings =
        (await _client
                .from('quiet_ratings')
                .select('visit_id, score')
                .eq('user_id', uid)
                .inFilter('visit_id', visitIds))
            as List<dynamic>;

    final names = {
      for (final p in places) p['id'] as String: p['name'] as String,
    };
    final quiet = {
      for (final r in ratings)
        r['visit_id'] as String: (r['score'] as num).toInt(),
    };

    return [
      for (final v in visits)
        VisitExportRow(
          placeName: names[v['place_id']] ?? 'Green space',
          start: DateTime.parse(v['entry_time'] as String).toLocal(),
          end: v['exit_time'] == null
              ? null
              : DateTime.parse(v['exit_time'] as String).toLocal(),
          preScore: (v['pre_score'] as num).toInt(),
          postScore: (v['post_score'] as num).toInt(),
          quietRating: quiet[v['visit_id']],
        ),
    ];
  }
}

final visitExportRepositoryProvider = Provider<VisitExportRepository>(
  (ref) => VisitExportRepository(Supabase.instance.client),
);
