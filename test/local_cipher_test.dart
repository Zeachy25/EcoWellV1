import 'package:ecowell/core/offline/local_cipher.dart';
import 'package:flutter_test/flutter_test.dart';

LocalCipher _cipher([int seed = 7]) =>
    LocalCipher(loadKey: () async => List<int>.generate(32, (i) => i * seed));

void main() {
  test('encrypts and decrypts text, including non-ASCII', () async {
    final c = _cipher();
    const plain = '{"name":"José","answers":"3,2,1,4","place":"Parke ñ"}';
    final stored = await c.encrypt(plain);
    expect(stored, startsWith('enc1:'));
    expect(stored, isNot(contains('José')));
    expect(await c.decrypt(stored), plain);
  });

  test('the same text encrypts differently each time (fresh nonce)', () async {
    final c = _cipher();
    expect(await c.encrypt('3,2,1,4'), isNot(await c.encrypt('3,2,1,4')));
  });

  test('old plain-text rows are read as they are', () async {
    expect(await _cipher().decrypt('3,2,1,4'), '3,2,1,4');
    expect(await _cipher().decryptOrNull(null), isNull);
  });

  test('a different key cannot read the data', () async {
    final stored = await _cipher(7).encrypt('secret');
    await expectLater(_cipher(9).decrypt(stored), throwsA(anything));
  });

  test('a tampered value is rejected', () async {
    final c = _cipher();
    final stored = await c.encrypt('secret');
    final last = stored[stored.length - 2];
    final tampered =
        stored.substring(0, stored.length - 2) +
        (last == 'A' ? 'B' : 'A') +
        stored.substring(stored.length - 1);
    await expectLater(c.decrypt(tampered), throwsA(anything));
  });
}
