import 'dart:io';

import 'package:desktop_flutter/backend/desktop_server_lifecycle_contract.dart';
import 'package:desktop_flutter/backend/local_https_certificate_store.dart';
import 'package:test/test.dart';

void main() {
  group('UIptvServerTest', () {
    test('startEnsureStop_lifecycleWorks', () async {
      final server = DesktopServerLifecycleContract();
      var started = false;
      try {
        expect(await server.ensureStarted(httpPort: '0'), isTrue);
        started = true;
        expect(await server.ensureStarted(httpPort: '0'), isFalse);
        expect(server.isRunning, isTrue);
      } finally {
        if (started) await server.stop();
      }
      expect(server.isRunning, isFalse);
      await server.stop();
    });

    test('getHttpPort_defaultsWhenBlank', () {
      final server = DesktopServerLifecycleContract();
      expect(server.getHttpPort(''), '8888');
    });

    test('startUsesConfiguredPort', () async {
      final server = DesktopServerLifecycleContract();
      var started = false;
      try {
        await server.start(httpPort: '0');
        started = true;
        expect(server.isRunning, isTrue);
      } finally {
        if (started) await server.stop();
      }
    });

    test('desktopApiUsesEphemeralLoopbackPortAndBearerToken', () async {
      final server = DesktopServerLifecycleContract();
      var started = false;
      try {
        await server.start(httpPort: '0');
        started = true;
        expect(server.desktopApiPort, greaterThan(0));
        expect(server.desktopApiLoopbackUrl, startsWith('http://127.0.0.1:'));
        expect(await server.desktopApiHealthStatus(), 401);
        expect(
          await server.desktopApiHealthStatus(
            bearerToken: server.desktopApiToken,
          ),
          200,
        );
      } finally {
        if (started) await server.stop();
      }
    });

    test(
      'startWhenConfiguredPortsAreAlreadyInUse_keepsDesktopApiAvailable',
      () async {
        final storage = Directory.systemTemp.createTempSync(
          'uiptv-https-fallback-test-',
        );
        final server = DesktopServerLifecycleContract(
          certificateStore: LocalHttpsCertificateStore(
            storageDirectory: storage,
          ),
        );
        var started = false;
        try {
          await server.start(
            httpPort: '18888',
            httpsPort: '18443',
            httpsEnabled: true,
          );
          started = true;
          expect(server.isRunning, isTrue);
          expect(server.desktopApiPort, greaterThan(0));
          expect(
            await server.desktopApiHealthStatus(
              bearerToken: server.desktopApiToken,
            ),
            200,
          );
        } finally {
          if (started) await server.stop();
          storage.deleteSync(recursive: true);
        }
      },
    );

    test('startWithHttpsEnabled_createsLocalTlsListener', () async {
      final storage = Directory.systemTemp.createTempSync(
        'uiptv-https-lifecycle-test-',
      );
      final server = DesktopServerLifecycleContract(
        certificateStore: LocalHttpsCertificateStore(storageDirectory: storage),
      );
      var started = false;
      try {
        await server.start(
          httpPort: '0',
          httpsPort: '18443',
          httpsEnabled: true,
        );
        started = true;
        expect(server.isRunning, isTrue);
        expect(await server.httpsManifestStatus(18443), 200);
        expect(await server.httpsCertificateFilesAreOwnerOnly(), isTrue);
      } finally {
        if (started) await server.stop();
        storage.deleteSync(recursive: true);
      }
    });

    test('getHttpsPort_defaultsWhenBlank', () {
      final server = DesktopServerLifecycleContract();
      expect(server.getHttpsPort(''), '8443');
    });
  });
}
