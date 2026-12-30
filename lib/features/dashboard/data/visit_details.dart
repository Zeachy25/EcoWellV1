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
    this.aiSummary,
    this.aiHelpful,
  });

  /// 0-4 each, in question order; null when not found.
  final List<int>? preAnswers;
  final List<int>? postAnswers;

  /// Times Start was tapped; null when not recorded (older visits, or
  /// supabase/visit_exercises.sql not run yet).
  final int? breathing;
  final int? grounding;

  /// The assistant's note about this visit (visits.ai_summary), if any.
  final String? aiSummary;

  /// "Was this helpful?": true, false or null (not rated yet).
  final bool? aiHelpful;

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
      int? breathing;
      int? grounding;
      String? aiSummary;
      bool? aiHelpful;

      // The three reads don't depend on each other, so they run at the same
      // time: the section waits for one round trip instead of three.
      Future<void> loadAnswers() async {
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
      }

      Future<void> loadExercises() async {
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
      }

      Future<void> loadNote() async {
        try {
          Map<String, dynamic>? row;
          try {
            row = await client
                .from('visits')
                .select('ai_summary, ai_summary_helpful')
                .eq('id', visitId)
                .maybeSingle();
          } on PostgrestException catch (e) {
            // ai_summary_helpful comes from ai_nudges.sql.
            if (e.code != '42703') rethrow;
            row = await client
                .from('visits')
                .select('ai_summary')
                .eq('id', visitId)
                .maybeSingle();
          }
          final text = (row?['ai_summary'] as String?)?.trim() ?? '';
          aiSummary = text.isEmpty ? null : text;
          aiHelpful = row?['ai_summary_helpful'] as bool?;
        } catch (e) {
          logDebug('Could not load the visit note: $e');
        }
      }

      await Future.wait([loadAnswers(), loadExercises(), loadNote()]);
      return VisitDetails(
        preAnswers: pre,
        postAnswers: post,
        breathing: breathing,
        grounding: grounding,
        aiSummary: aiSummary,
        aiHelpful: aiHelpful,
      );
    });
