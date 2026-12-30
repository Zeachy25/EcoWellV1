import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../explore/data/community_places_repository.dart';
import '../../runs/data/run_repository.dart';
import '../../runs/data/run_sync_service.dart';
import '../../runs/domain/run_models.dart';
import '../../runs/domain/run_route.dart';
import '../data/community_repository.dart';
import '../domain/post_attachment.dart';
import 'community_consent.dart';
import 'community_post_composer.dart';

/// Creates an Explore feed post. Opened empty by the + button, or with a
/// visit or run already attached by the share buttons after a visit or a
/// run and on their details screens.
class CreatePostScreen extends ConsumerWidget {
  const CreatePostScreen({super.key, this.attachment});

  final PostAttachment? attachment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CommunityPostComposer(
      submitLabel: 'Post',
      maxPhotos: 4,
      initialAttachment: attachment,
      lockAttachment: attachment != null,
      canSubmit: () => ensureCommunityConsent(context, ref),
      onSubmit: (draft) => _send(ref, draft),
    );
  }

  static Future<void> _send(WidgetRef ref, CommunityPostDraft draft) async {
    final repo = ref.read(communityRepositoryProvider);
    switch (draft.attachment) {
      case RunAttachment(:final run):
        await _sendRun(ref, repo, run, draft);
      case VisitAttachment(:final visitId):
        try {
          await repo.createVisitPost(
            visitId: visitId,
            caption: draft.caption,
            photos: draft.photos,
          );
        } on PostgrestException catch (e) {
          if (e.message.contains('Visit not found')) {
            throw const ShareException(
              'This visit is not on the server yet. Connect to the internet '
              'and try again in a moment.',
            );
          }
          rethrow;
        }
      case null
          when draft.placeRating != null && draft.userPlace != null:
        await repo.createRatedPost(
          userPlaceId: draft.userPlace!.id,
          rating: draft.placeRating!,
          caption: draft.caption,
          photos: draft.photos,
        );
        // This post may have made the place popular.
        ref.invalidate(communityPlacesProvider);
      case null:
        await repo.createPost(
          placeId: draft.place?.id,
          placeLabel: draft.placeLabel,
          userPlaceId: draft.userPlace?.id,
          caption: draft.caption,
          photos: draft.photos,
        );
    }
  }

  static Future<void> _sendRun(
    WidgetRef ref,
    CommunityRepository repo,
    RunRecord run,
    CommunityPostDraft draft,
  ) async {
    // A run saved offline is still on the phone only: upload it first.
    if (run.status != RunStatus.synced) {
      try {
        await ref.read(runSyncServiceProvider).syncAll();
        ref.invalidate(runHistoryProvider);
      } catch (_) {
        // The post call below says whether the server has the run.
      }
    }
    final route = shareableRoute(
      [for (final p in run.path) p.latLng],
      hideEnds: draft.hideRouteEnds,
    );
    try {
      await repo.createRunPost(
        runId: run.id,
        title: run.displayTitle,
        route: route,
        caption: draft.caption,
        photos: draft.photos,
        placeId: draft.place?.id,
      );
    } on PostgrestException catch (e) {
      if (e.message.contains('Run not found')) {
        throw const ShareException(
          'Your run has not uploaded yet. Connect to the internet and try '
          'again.',
        );
      }
      rethrow;
    }
  }
}
