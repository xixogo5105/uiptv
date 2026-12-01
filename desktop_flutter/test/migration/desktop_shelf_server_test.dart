import 'dart:io';

import 'package:desktop_flutter/backend/desktop_shelf_server.dart';
import 'package:desktop_flutter/backend/desktop_api_security.dart';
import 'package:desktop_flutter/backend/lan_access_policy.dart';
import 'package:desktop_flutter/backend/local_https_certificate_store.dart';
import 'package:desktop_flutter/backend/server_addressing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test(
    'serves loopback HTTP and HTTPS and shuts down both listeners',
    () async {
      final directory = await Directory.systemTemp.createTemp('shelf-server-');
      addTearDown(() => directory.delete(recursive: true));
      final addressing = ServerAddressing(
        readConfiguration: () =>
            (httpPort: '0', httpsEnabled: true, httpsPort: '0'),
        lanEnabled: () => false,
      );
      final certificateStore = LocalHttpsCertificateStore(
        storageDirectory: directory,
      );
      final certificate = certificateStore.certificateForHosts(
        addressing.bindAddresses,
      );
      var handlerCalls = 0;
      final server = DesktopShelfServer(
        handler: (_) {
          handlerCalls++;
          return Response.ok('ready');
        },
        addressing: addressing,
        certificateStore: certificateStore,
        apiSecurityFilter: const DesktopApiSecurityFilter('local-test-token'),
        accessPolicy: LanAccessPolicy(
          isEnabled: () => false,
          isPairingKeyAuthorized: (_) => false,
          nowMilliseconds: () => 0,
        ),
      );

      await server.start();
      expect(server.isRunning, isTrue);
      expect(server.httpPort, greaterThan(0));
      expect(server.httpsPort, greaterThan(0));
      final client = _pinnedClient(certificate);
      addTearDown(client.close);
      final httpResponse = await (await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/health'),
      )).close();
      expect(httpResponse.statusCode, 200);
      expect(
        await httpResponse.transform(const SystemEncoding().decoder).join(),
        'ready',
      );
      final httpsResponse = await (await client.getUrl(
        Uri.parse('https://localhost:${server.httpsPort}/health'),
      )).close();
      expect(httpsResponse.statusCode, 200);
      expect(
        await httpsResponse.transform(const SystemEncoding().decoder).join(),
        'ready',
      );

      final callsBeforeRejectedRequests = handlerCalls;
      final spoofedHostRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/health'),
      );
      spoofedHostRequest.headers.set(
        'Host',
        'attacker.test:${server.httpPort}',
      );
      final spoofedHost = await spoofedHostRequest.close();
      expect(spoofedHost.statusCode, 403);
      final foreignOriginRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/health'),
      );
      foreignOriginRequest.headers.set(
        'Origin',
        'http://attacker.test:${server.httpPort}',
      );
      final foreignOrigin = await foreignOriginRequest.close();
      expect(foreignOrigin.statusCode, 403);
      final crossSiteRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/health'),
      );
      crossSiteRequest.headers.set('Sec-Fetch-Site', 'cross-site');
      final crossSite = await crossSiteRequest.close();
      expect(crossSite.statusCode, 403);
      expect(handlerCalls, callsBeforeRejectedRequests);

      final apiUnauthorized = await (await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/api/v1/health'),
      )).close();
      expect(apiUnauthorized.statusCode, 401);
      expect(
        await apiUnauthorized.transform(const SystemEncoding().decoder).join(),
        '{"error":"Missing or invalid desktop API token"}',
      );
      final apiAuthorizedRequest = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.httpPort}/api/v1/health'),
      );
      apiAuthorizedRequest.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer local-test-token',
      );
      final apiAuthorized = await apiAuthorizedRequest.close();
      expect(apiAuthorized.statusCode, 200);

      final untrustedClient = _pinnedClient(
        LocalHttpsCertificate(
          fingerprint: '00:11:22',
          publicKey: certificate.publicKey,
          subjectAlternativeNames: certificate.subjectAlternativeNames,
          certificatePem: certificate.certificatePem,
          privateKeyPem: certificate.privateKeyPem,
          protection: certificate.protection,
        ),
      );
      addTearDown(untrustedClient.close);
      await expectLater(
        untrustedClient.getUrl(
          Uri.parse('https://localhost:${server.httpsPort}/health'),
        ),
        throwsA(isA<HandshakeException>()),
      );

      await server.stop();
      expect(server.isRunning, isFalse);
    },
  );
}

HttpClient _pinnedClient(LocalHttpsCertificate trusted) =>
    HttpClient()
      ..badCertificateCallback = (peer, host, _) =>
          trusted.acceptsPeer(peer, host);
