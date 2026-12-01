import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/remote_sync_transfer_cipher.dart';
import 'package:test/test.dart';

const _transferSecret = 'AbCdEfGhIjKlMnOpQrStUw';
const _sessionId = 'cross-platform-session-1';
const _expectedPayload = 'UIPTV remote sync cross-platform vector\n';
const _versionTwoVectorHex =
    '5549505456525332000102030405060708090a0b0c0d0e0f101112131415161718191a1b5c2604f15ac119582d2e0d00891f5893896b834d3247de2a5cd41d3c06d45c2b354e7dc9787dd7191a0ab91e0272ac8749c1a68343563bb3';

Future<Directory> _newTempDirectory() =>
    Directory.systemTemp.createTemp('remote-sync-cipher-');

Uint8List _vectorRandomBytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (index) => index & 0xff));

void main() {
  group('RemoteSyncTransferCipherInteropTest', () {
    test('decryptsVersionTwoCrossPlatformVector', () async {
      final directory = await _newTempDirectory();
      addTearDown(() => directory.delete(recursive: true));
      final encrypted = File('${directory.path}/vector.bin');
      final decrypted = File('${directory.path}/vector.txt');
      await encrypted.writeAsBytes(
        _hexBytes(_versionTwoVectorHex),
        flush: true,
      );

      await RemoteSyncTransferCipher.decrypt(
        encrypted: encrypted,
        decrypted: decrypted,
        transferSecret: _transferSecret,
        sessionId: _sessionId,
      );

      expect(await decrypted.readAsString(encoding: utf8), _expectedPayload);
    });

    test('encryptsVersionTwoCrossPlatformVector', () async {
      final directory = await _newTempDirectory();
      addTearDown(() => directory.delete(recursive: true));
      final source = File('${directory.path}/payload.txt');
      final encrypted = File('${directory.path}/encrypted.bin');
      await source.writeAsString(_expectedPayload, encoding: utf8, flush: true);

      await RemoteSyncTransferCipher.encrypt(
        source: source,
        encrypted: encrypted,
        transferSecret: _transferSecret,
        sessionId: _sessionId,
        randomBytes: _vectorRandomBytes,
      );

      expect(_hex(await encrypted.readAsBytes()), _versionTwoVectorHex);
    });

    test('wrongSecretAndModifiedAuthenticationTagAreRejected', () async {
      final directory = await _newTempDirectory();
      addTearDown(() => directory.delete(recursive: true));
      final vector = _hexBytes(_versionTwoVectorHex);
      final encrypted = File('${directory.path}/vector.bin');
      final decrypted = File('${directory.path}/vector.txt');

      await encrypted.writeAsBytes(vector, flush: true);
      await expectLater(
        RemoteSyncTransferCipher.decrypt(
          encrypted: encrypted,
          decrypted: decrypted,
          transferSecret: 'AAAAAAAAAAAAAAAAAAAAAA',
          sessionId: _sessionId,
        ),
        throwsA(isA<RemoteSyncCipherException>()),
      );

      vector[vector.length - 1] ^= 0x01;
      await encrypted.writeAsBytes(vector, flush: true);
      await expectLater(
        RemoteSyncTransferCipher.decrypt(
          encrypted: encrypted,
          decrypted: decrypted,
          transferSecret: _transferSecret,
          sessionId: _sessionId,
        ),
        throwsA(isA<RemoteSyncCipherException>()),
      );
      expect(await encrypted.length(), greaterThan(8));
    });
  });
}

List<int> _hexBytes(String value) => [
  for (var index = 0; index < value.length; index += 2)
    int.parse(value.substring(index, index + 2), radix: 16),
];

String _hex(List<int> bytes) =>
    bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
