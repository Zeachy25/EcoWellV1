import 'dart:math';

/// The order of the Explore feed, so it does not show the same post on top
/// every time the app opens (no machine learning, two simple rules):
///
/// 1. Posts the user has not seen yet come first, newest first (the order
///    the server sends them in).
/// 2. Then the posts already seen, shuffled.
///
/// So when everything has been seen, the whole list is shuffled and each
/// open or refresh starts with different posts. [random] is for tests.
List<T> orderFeed<T>(
  List<T> posts, {
  required String Function(T post) idOf,
  required bool Function(String id) isSeen,
  Random? random,
}) {
  final unseen = <T>[];
  final seen = <T>[];
  for (final p in posts) {
    (isSeen(idOf(p)) ? seen : unseen).add(p);
  }
  seen.shuffle(random ?? Random());
  return [...unseen, ...seen];
}
