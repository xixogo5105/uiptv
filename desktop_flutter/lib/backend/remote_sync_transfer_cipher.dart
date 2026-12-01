import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class RemoteSyncCipherException implements Exception {
  const RemoteSyncCipherException();
}

/// File based remote-sync encryption contract shared across platforms.
class RemoteSyncTransferCipher {
  const RemoteSyncTransferCipher._();

  static const List<int> _magic = [
    0x55,
    0x49,
    0x50,
    0x54,
    0x56,
    0x52,
    0x53,
    0x32,
  ]; // UIPTVRS2
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _tagLength = 16;
  static const int _iterations = 210000;
  static const int _keyLengthBits = 256;

  static final AesGcm _cipher = AesGcm.with256bits();
  static final Pbkdf2 _kdf = Pbkdf2.hmacSha256(
    iterations: _iterations,
    bits: _keyLengthBits,
  );

  static Future<void> decrypt({
    required File encrypted,
    required File decrypted,
    required String transferSecret,
    required String sessionId,
  }) async {
    try {
      final bytes = await encrypted.readAsBytes();
      final headerLength = _magic.length + _saltLength + _nonceLength;
      if (bytes.length < headerLength + _tagLength || !_hasMagic(bytes)) {
        throw const RemoteSyncCipherException();
      }
      var offset = _magic.length;
      final salt = bytes.sublist(offset, offset += _saltLength);
      final nonce = bytes.sublist(offset, offset += _nonceLength);
      final encryptedBody = bytes.sublist(offset);
      final ciphertext = encryptedBody.sublist(
        0,
        encryptedBody.length - _tagLength,
      );
      final tag = encryptedBody.sublist(encryptedBody.length - _tagLength);
      final key = await _deriveKey(transferSecret, sessionId, salt);
      final cleartext = await _cipher.decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
        secretKey: key,
      );
      await decrypted.writeAsBytes(cleartext, flush: true);
    } on SecretBoxAuthenticationError {
      throw const RemoteSyncCipherException();
    } on RemoteSyncCipherException {
      rethrow;
    } on FileSystemException {
      rethrow;
    } on Object {
      throw const RemoteSyncCipherException();
    }
  }

  static Future<void> encrypt({
    required File source,
    required File encrypted,
    required String transferSecret,
    required String sessionId,
    required Uint8List Function(int length) randomBytes,
  }) async {
    final random = randomBytes(_saltLength + _nonceLength);
    if (random.length != _saltLength + _nonceLength) {
      throw ArgumentError(
        'Remote sync random source returned an invalid length',
      );
    }
    final salt = random.sublist(0, _saltLength);
    final nonce = random.sublist(_saltLength);
    final key = await _deriveKey(transferSecret, sessionId, salt);
    final sourceBytes = await source.readAsBytes();
    final box = await _cipher.encrypt(
      sourceBytes,
      secretKey: key,
      nonce: nonce,
    );
    await encrypted.writeAsBytes(<int>[
      ..._magic,
      ...salt,
      ...nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ], flush: true);
  }

  static Future<SecretKey> _deriveKey(
    String transferSecret,
    String sessionId,
    List<int> salt,
  ) => _kdf.deriveKeyFromPassword(
    password: '$transferSecret:$sessionId',
    nonce: salt,
  );

  static bool _hasMagic(List<int> bytes) {
    for (var index = 0; index < _magic.length; index++) {
      if (bytes[index] != _magic[index]) return false;
    }
    return true;
  }
}
