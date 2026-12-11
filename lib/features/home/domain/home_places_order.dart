/// Which green spaces the Home "Green spaces" list shows, so it is not the
/// same first places every time (no score, two simple rules):
///
/// 1. Places the user has never finished a visit at come first.
/// 2. The list rotates: each app open starts [offset] places further on,
///    so over a few opens every place is shown. Unvisited places rotate
///    among themselves; visited ones only fill in when fewer than [count]
///    unvisited places are left.
List<T> pickHomePlaces<T>(
  List<T> places, {
  required bool Function(T place) visited,
  required int offset,
  int count = 5,
}) {
  final notVisited = [
    for (final p in places)
      if (!visited(p)) p,
  ];
  final done = [
    for (final p in places)
      if (visited(p)) p,
  ];
  final picked = _rotate(notVisited, offset).take(count).toList();
  if (picked.length < count) {
    picked.addAll(_rotate(done, offset).take(count - picked.length));
  }
  return picked;
}

List<T> _rotate<T>(List<T> list, int offset) {
  if (list.isEmpty) return list;
  final start = offset % list.length;
  return [...list.sublist(start), ...list.sublist(0, start)];
}
