/// A visit that lives on the phone until the server has it. Every open visit
/// is kept here (one started online too, under its server id), so it can be
/// finished without a connection; `VisitSyncService` uploads it as soon as
/// the network returns.
class QueuedVisit {
  const QueuedVisit({
    required this.id,
    required this.userId,
    required this.placeId,
    required this.placeName,
    required this.entryTime,
    required this.status,
    this.serverVisitId,
    this.preAnswers,
    this.postAnswers,
    this.quietRating,
    this.exitTime,
  });

  /// Client-generated id (the server id is added by [serverVisitId]).
  final String id;
  final String userId;
  final String placeId;

  /// Kept on the phone so the Home card can name the place offline.
  final String placeName;

  /// Set once the visit row exists in Supabase.
  final String? serverVisitId;

  /// When the user arrived (the geofence arrival, or when the visit was
  /// started by hand).
  final DateTime entryTime;

  /// When the visit ended: the user left the place or tapped End visit.
  /// Sent with the finish, so a late sync does not lengthen the visit.
  final DateTime? exitTime;

  /// PSS-4 answers, 4 numbers 0-4 each.
  final List<int>? preAnswers;
  final List<int>? postAnswers;
  final int? quietRating;
  final QueuedVisitStatus status;

  bool get isFinished => status == QueuedVisitStatus.pendingSync;

  QueuedVisit copyWith({
    String? serverVisitId,
    DateTime? entryTime,
    DateTime? exitTime,
    List<int>? preAnswers,
    List<int>? postAnswers,
    int? quietRating,
    QueuedVisitStatus? status,
  }) {
    return QueuedVisit(
      id: id,
      userId: userId,
      placeId: placeId,
      placeName: placeName,
      serverVisitId: serverVisitId ?? this.serverVisitId,
      entryTime: entryTime ?? this.entryTime,
      exitTime: exitTime ?? this.exitTime,
      preAnswers: preAnswers ?? this.preAnswers,
      postAnswers: postAnswers ?? this.postAnswers,
      quietRating: quietRating ?? this.quietRating,
      status: status ?? this.status,
    );
  }
}

enum QueuedVisitStatus {
  /// Started, still going. The user is inside the green space.
  inProgress,

  /// Post answers and Quiet rating are stored, waiting for the network.
  pendingSync,

  /// Cancelled while offline, waiting to be marked abandoned on the server.
  abandoned,
}
