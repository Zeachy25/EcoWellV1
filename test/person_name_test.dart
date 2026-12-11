import 'package:ecowell/features/auth/domain/person_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('joins the parts the way EcoWell shows names', () {
    const n = PersonName(
      first: 'Juan',
      middleInitial: 's',
      last: 'Dela Cruz',
      suffix: 'Jr.',
    );
    expect(n.full, 'Juan S. Dela Cruz Jr.');
    expect(const PersonName(first: 'Ana', last: 'Reyes').full, 'Ana Reyes');
  });

  test('middle initial is always one letter and a dot', () {
    expect(PersonName.initial('santos'), 'S.');
    expect(PersonName.initial('S.'), 'S.');
    expect(PersonName.initial('  '), '');
  });

  test('splits an existing full name', () {
    final a = PersonName.fromFull('Juan S. Dela Cruz Jr.');
    expect(a.first, 'Juan');
    expect(a.middleInitial, 'S.');
    expect(a.last, 'Dela Cruz');
    expect(a.suffix, 'Jr.');

    final b = PersonName.fromFull('Ana Reyes');
    expect(b.first, 'Ana');
    expect(b.last, 'Reyes');

    final d = PersonName.fromFull('Maria Clara Dela Cruz');
    expect(d.first, 'Maria Clara');
    expect(d.last, 'Dela Cruz');

    final c = PersonName.fromFull('Mika');
    expect(c.first, 'Mika');
    expect(c.last, '');
  });

  test('columns for the profile row', () {
    const n = PersonName(first: ' Ana ', last: 'Reyes');
    expect(n.toColumns(), {
      'full_name': 'Ana Reyes',
      'first_name': 'Ana',
      'middle_initial': null,
      'last_name': 'Reyes',
      'suffix': null,
    });
  });
}
