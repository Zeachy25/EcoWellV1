import 'dart:math';

/// A fresh random UUID v4, e.g. `3f2b8c1e-9a4d-4e7f-b2c6-0d1e2f3a4b5c`.
///
/// Used for rows that are created on the phone first and uploaded later:
/// the same id is saved locally and sent with the insert, so retrying an
/// upload never creates a second row.
String newUuidV4() {
  final rand = Random.secure();
  String hex(int digits) {
    var s = '';
    while (s.length < digits) {
      s += rand.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
    }
    return s.substring(0, digits);
  }

  const variants = '89ab';
  return '${hex(8)}-${hex(4)}-4${hex(3)}-'
      '${variants[rand.nextInt(variants.length)]}${hex(3)}-${hex(12)}';
}
