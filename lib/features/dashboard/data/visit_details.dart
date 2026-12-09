import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/logger.dart';

/// What the visit summary adds to a dashboard visit: the 4 PSS-4 answers
/// when the person arrived and when they left, and the exercises they used.
class VisitDetails {
  const VisitDetails({
    this.preAnswers,
    this.postAnswers,
    this.breathing,
    this.grounding,
  });

  /// 0-4 each, in question order; null when not found.
  final List<int>? preAnswers;
  final List<int>? postAnswers;

  /// Times Start was tapped; null when not recorded (older visits, or
  /// supabase/visit_exercises.sql not run yet).
  final int? breathing;
  final int? grounding;

  bool get hasAnswers => preAnswers != null && postAnswers != null;
  bool get hasExercises => breathing != null && grounding != null;

  /// Reads one assessment row's q1-q4, or null when one is missing.
  static List<int>? answersOf(Map<String, dynamic>? row) {
    if (row == null) return null;
    final out = <int>[];
    for (final k in const ['q1', 'q2', 'q3', 'q4']) {
      final v = row[k];
      if (v is! num) return null;
      out.add(v.toInt());
    }
    return out;
  }
}

/// Answers and exercises of one visit (by its id), read on demand.
final visitDetailsProvider = FutureProvider.autoDispose
    .family<VisitDetails, String>((ref, visitId) async {
      final client = Supabase.instance.client;
      List<int>? pre;
      List<int>? post;
      try {
        final rows = await client
            .from('assessments')
            .select('type, q1, q2, q3, q4')
            .eq('visit_id', visitId);
        for (final row in rows) {
          final r = Map<String, dynamic>.from(row);
          if (r['type'] == 'pre') pre = VisitDetails.answersOf(r);
          if (r['type'] == 'post') post = VisitDetails.answersOf(r);
        }
      } catch (e) {
        logDebug('Could not load the visit answers: $e');
      }
      int? breathing;
      int? grounding;
      try {
        final row = await client
            .from('visits')
            .select('breathing_count, grounding_count')
            .eq('id', visitId)
            .maybeSingle();
        breathing = (row?['breathing_count'] as num?)?.toInt();
        grounding = (row?['grounding_count'] as num?)?.toInt();
      } catch (e) {
        // The columns come from visit_exercises.sql.
        logDebug('Could not load the visit exercises: $e');
      }
      return VisitDetails(
        preAnswers: pre,
        postAnswers: post,
        breathing: breathing,
        grounding: grounding,
      );
    });
