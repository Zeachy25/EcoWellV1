import '../../map/domain/green_space.dart';
import '../../runs/domain/run_models.dart';

/// What a post is about besides its photos: one visit or one run. The share
/// buttons after a visit or a run open the composer with one already set;
/// the + button lets the user pick one from their recent activity.
sealed class PostAttachment {
  const PostAttachment();
}

/// A finished visit that the server has (an id that exists there).
class VisitAttachment extends PostAttachment {
  const VisitAttachment({
    required this.visitId,
    required this.placeId,
    required this.entryTime,
    required this.minutes,
    required this.reduction,
    this.place,
    this.placeName,
  });

  final String visitId;
  final String placeId;
  final DateTime entryTime;
  final int minutes;

  /// Before minus after. Positive = stress went down.
  final int reduction;

  /// Filled in when the caller already has it (the visit screens).
  final GreenSpace? place;
  final String? placeName;

  String get displayPlaceName => place?.name ?? placeName ?? 'Green space';
}

/// A saved Quick Run. It must be on the server before it can be posted.
class RunAttachment extends PostAttachment {
  const RunAttachment(this.run);

  final RunRecord run;
}
