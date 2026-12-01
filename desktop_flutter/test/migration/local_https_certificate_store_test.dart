import 'dart:io';

import 'package:desktop_flutter/backend/local_https_certificate_store.dart';
import 'package:test/test.dart';

void main() {
  test('certificateIsExtendedForLanHostsWithoutChangingItsKeyPair', () {
    final storage = Directory.systemTemp.createTempSync(
      'uiptv-https-certificate-test-',
    );
    try {
      final store = LocalHttpsCertificateStore(storageDirectory: storage);
      final loopback = store.certificateForHosts(['127.0.0.1']);
      final lan = store.certificateForHosts(['127.0.0.1', '192.168.1.20']);

      expect(loopback.fingerprint, isNot(lan.fingerprint));
      expect(lan.publicKey, loopback.publicKey);
      expect(lan.subjectAlternativeNames, contains('192.168.1.20'));
      expect(
        LocalHttpsCertificateStore(storageDirectory: storage)
            .certificateForHosts(['127.0.0.1', '192.168.1.20'])
            .fingerprint,
        lan.fingerprint,
      );
      expect(lan.certificatePem, isNotEmpty);
      expect(lan.privateKeyPem, isNotEmpty);
      expect(store.keyStoreFile.existsSync(), isTrue);
      expect(store.protectionFile.existsSync(), isTrue);
      expect(store.filesAreOwnerOnly(), isTrue);
    } finally {
      storage.deleteSync(recursive: true);
    }
  });
}
