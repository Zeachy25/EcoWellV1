/// A name in parts, as entered at sign-up and in Edit Profile:
/// first, optional middle initial, last, optional suffix.
class PersonName {
  const PersonName({
    required this.first,
    this.middleInitial = '',
    required this.last,
    this.suffix = '',
  });

  final String first;
  final String middleInitial;
  final String last;
  final String suffix;

  /// Choices for the Suffix dropdown ('' = None).
  static const suffixes = ['', 'Jr.', 'Sr.', 'II', 'III', 'IV', 'V'];

  /// The name shown across EcoWell: "Juan S. Dela Cruz Jr.".
  String get full => [
    first.trim(),
    initial(middleInitial),
    last.trim(),
    suffix.trim(),
  ].where((p) => p.isNotEmpty).join(' ');

  /// "s" / "S" / "S." / "Santos" become "S."; empty stays empty.
  static String initial(String text) {
    final t = text.trim().replaceAll('.', '');
    if (t.isEmpty) return '';
    return '${t[0].toUpperCase()}.';
  }

  /// Words that start a Filipino last name ("Dela Cruz", "De Leon",
  /// "San Juan", "Sta. Maria").
  static const _particles = {
    'de', 'del', 'dela', 'della', 'delos', 'los', 'la', 'las', 'san',
    'santa', 'sta', 'sto', 'santo', 'van', 'von', 'di', 'da', 'du',
  };

  /// Best guess for an account that only has a full name (older accounts,
  /// Google sign-ups). A known suffix at the end is the suffix; a
  /// one-letter word is the middle initial and everything after it is the
  /// last name; otherwise the last word (with "Dela", "San", ... before it)
  /// is the last name and the rest is the first name.
  factory PersonName.fromFull(String full) {
    final words = full.trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const PersonName(first: '', last: '');

    String bare(String w) => w.toLowerCase().replaceAll(RegExp(r'[.,]'), '');

    var suffix = '';
    if (words.length > 2) {
      for (final s in suffixes.where((s) => s.isNotEmpty)) {
        if (bare(s) == bare(words.last)) {
          suffix = s;
          words.removeLast();
          break;
        }
      }
    }
    if (words.length == 1) {
      return PersonName(first: words.first, last: '', suffix: suffix);
    }

    // "Juan S. Dela Cruz": the initial splits first and last name.
    for (var i = 1; i < words.length - 1; i++) {
      if (bare(words[i]).length == 1) {
        return PersonName(
          first: words.sublist(0, i).join(' '),
          middleInitial: initial(words[i]),
          last: words.sublist(i + 1).join(' '),
          suffix: suffix,
        );
      }
    }

    // "Maria Dela Cruz": particles before the last word join the last name.
    var start = words.length - 1;
    while (start > 1 && _particles.contains(bare(words[start - 1]))) {
      start--;
    }
    return PersonName(
      first: words.sublist(0, start).join(' '),
      last: words.sublist(start).join(' '),
      suffix: suffix,
    );
  }

  /// Columns in public.profiles (plus full_name).
  Map<String, dynamic> toColumns() => {
    'full_name': full,
    'first_name': first.trim(),
    'middle_initial': initial(middleInitial).isEmpty
        ? null
        : initial(middleInitial),
    'last_name': last.trim(),
    'suffix': suffix.trim().isEmpty ? null : suffix.trim(),
  };
}
