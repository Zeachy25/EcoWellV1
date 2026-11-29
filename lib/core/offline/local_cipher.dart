import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypts personal data before it is written to the phone's database
/// (NFR-04): cached server responses, queued PSS-4 answers and run paths.
///
/// AES-256-GCM with a random 256-bit key that is created once and kept in
/// Android's Keystore (flutter_secure_storage). Each value gets a fresh
/// nonce, and GCM's tag detects tampering.
///
/// Text written before encryption existed has no prefix and is returned
/// unchanged, so older rows keep working and are encrypted when rewritten.
class LocalCipher {
  LocalCipher({Future<List<int>> Function()? loadKey})
    : _loadKey = loadKey ?? _keyFromSecureStorage;

  static final LocalCipher instance = LocalCipher();

  static const _prefix = 'enc1:';
  static const _keyName = 'ecowell.local_db_key.v1';

  final Future<List<int>> Function() _loadKey;
  final _algorithm = AesGcm.with256bits();
  Future<SecretKey>? _key;

  Future<SecretKey> get _secretKey =>
      _key ??= _loadKey().then((bytes) => SecretKey(bytes));

  static Future<List<int>> _keyFromSecureStorage() async {
    const storage = FlutterSecureStorage();
    final saved = await storage.read(key: _keyName);
    if (saved != null) return base64Decode(saved);
    final rand = Random.secure();
    final bytes = List<int>.generate(32, (_) => rand.nextInt(256));
    await storage.write(key: _keyName, value: base64Encode(bytes));
    return bytes;
  }

  static bool isEncrypted(String? value) =>
      value != null && value.startsWith(_prefix);

  Future<String> encrypt(String plain) async {
    final box = await _algorithm.encrypt(
      utf8.encode(plain),
      secretKey: await _secretKey,
    );
    return _prefix + base64Encode(box.concatenation());
  }

  /// The plain text; values without the prefix are returned as they are.
  Future<String> decrypt(String stored) async {
    if (!isEncrypted(stored)) return stored;
    final box = SecretBox.fromConcatenation(
      base64Decode(stored.substring(_prefix.length)),
      nonceLength: _algorithm.nonceLength,
      macLength: _algorithm.macAlgorithm.macLength,
    );
    final clear = await _algorithm.decrypt(box, secretKey: await _secretKey);
    return utf8.decode(clear);
  }

  Future<String?> encryptOrNull(String? plain) async =>
      plain == null ? null : encrypt(plain);

  Future<String?> decryptOrNull(String? stored) async =>
      stored == null ? null : decrypt(stored);
}
