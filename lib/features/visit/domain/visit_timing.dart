/// Visit times. The time in nature runs from the Start tap to the End
/// visit tap. Separately, the geofence reports when the user arrived at
/// and left the place ([GeofenceEvent.time]); these pure rules decide which
/// of those belong to a visit, so the visit screen, the phone store and the
/// server agree.
library;

/// An arrival this long before Start belongs to an earlier stay, a
/// departure this long after End visit is not watched for, and an open
/// visit older than this is not resumed (it was left open by mistake).
const visitMaxAge = Duration(hours: 12);

/// Which geofence arrival and departure belong to a visit that ran from
/// [entry] (Start) to [end] (End visit).
///
/// - A [departure] before Start means the user had already left when they
///   tapped Start: neither time is this visit's.
/// - The [arrival] counts when it is not after [end] and not more than
///   [visitMaxAge] before Start (it may come after Start when Start was
///   tapped just before the geofence noticed the user).
/// - The [departure] counts when it came after Start (the user left before
///   tapping End visit). A departure after End visit is added later.
({DateTime? arrived, DateTime? departed}) visitPlaceTimes({
  required DateTime entry,
  required DateTime end,
  DateTime? arrival,
  DateTime? departure,
}) {
  if (departure != null && departure.isBefore(entry)) {
    return (arrived: null, departed: null);
  }
  final arrived =
      arrival != null &&
          !arrival.isAfter(end) &&
          entry.difference(arrival) <= visitMaxAge
      ? arrival
      : null;
  return (arrived: arrived, departed: departure);
}

/// When a visit ended: the geofence [departure] when the user left before
/// tapping End visit ([endTapped]), otherwise the tap. Never before
/// [entry], so the duration is never negative.
DateTime visitEndTime({
  required DateTime entry,
  required DateTime endTapped,
  DateTime? departure,
}) {
  var end = endTapped;
  if (departure != null &&
      departure.isAfter(entry) &&
      departure.isBefore(endTapped)) {
    end = departure;
  }
  return end.isBefore(entry) ? entry : end;
}

/// True when an open visit should not be resumed: it started more than
/// [visitMaxAge] ago, so it was left open and the user is on a new visit.
bool isStaleVisit({required DateTime entry, required DateTime now}) =>
    now.difference(entry) > visitMaxAge;
