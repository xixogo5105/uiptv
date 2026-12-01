import 'dart:io';

import 'package:desktop_flutter/backend/remote_sync_certificate_pin_store.dart';
import 'package:test/test.dart';

void main() {
  test('pins are normalized, host-port scoped, durable, and removable', () {
    final directory = Directory.systemTemp.createTempSync('remote-sync-pins-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/pins.json');
    final store = RemoteSyncCertificatePinStore(file: file);
    const fingerprint = 'AA:BB:CC:DD';

    expect(
      () => store.pin('sync.example.test', 8443, fingerprint),
      throwsArgumentError,
    );
    final sha256 = List<String>.filled(32, 'ab').join(':');
    store.pin('SYNC.EXAMPLE.TEST', 8443, sha256);

    expect(
      store.isPinned('sync.example.test', 8443, sha256.toUpperCase()),
      isTrue,
    );
    expect(store.isPinned('sync.example.test', 9443, sha256), isFalse);
    expect(store.isPinned('other.example.test', 8443, sha256), isFalse);
    expect(file.existsSync(), isTrue);

    final reloaded = RemoteSyncCertificatePinStore(file: file);
    expect(reloaded.fingerprintFor('sync.example.test', 8443),
        List<String>.filled(32, 'AB').join());
    expect(reloaded.remove('sync.example.test', 8443), isTrue);
    expect(reloaded.remove('sync.example.test', 8443), isFalse);
    expect(RemoteSyncCertificatePinStore(file: file).fingerprintFor(
      'sync.example.test',
      8443,
    ), isNull);
  });
}
