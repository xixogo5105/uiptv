import 'package:desktop_flutter/backend/local_request_origin_policy.dart';
import 'package:test/test.dart';

void main() {
  const policy = LocalRequestOriginPolicy();

  LocalRequestOriginInput input({
    String scheme = 'http',
    String? host = '127.0.0.1:8888',
    String? origin,
    String? fetchSite,
    int port = 8888,
    Set<String> allowedHosts = const {'127.0.0.1', '192.168.1.20'},
  }) => (
    scheme: scheme,
    hostHeader: host,
    originHeader: origin,
    fetchSite: fetchSite,
    serverPort: port,
    allowedHosts: allowedHosts,
  );

  test('allows loopback and configured LAN hosts on the listener port', () {
    expect(policy.authorize(input()).allowed, isTrue);
    expect(
      policy
          .authorize(
            input(
              scheme: 'https',
              host: '192.168.1.20:8443',
              port: 8443,
              origin: 'https://192.168.1.20:8443',
            ),
          )
          .allowed,
      isTrue,
    );
  });

  test('rejects missing, spoofed, malformed or wrong-port Host headers', () {
    for (final candidate in <String?>[
      null,
      '',
      'attacker.test:8888',
      '127.0.0.1:9999',
      'user@127.0.0.1:8888',
      '127.0.0.1:8888/path',
    ]) {
      expect(
        policy.authorize(input(host: candidate)).allowed,
        isFalse,
        reason: 'Host $candidate must be rejected',
      );
    }
  });

  test('requires Origin to match Host scheme host and port', () {
    expect(
      policy.authorize(input(origin: 'http://127.0.0.1:8888')).allowed,
      isTrue,
    );
    for (final origin in <String>[
      'https://127.0.0.1:8888',
      'http://localhost:8888',
      'http://127.0.0.1:9999',
      'http://127.0.0.1:8888/path',
      'http://user@127.0.0.1:8888',
    ]) {
      expect(
        policy.authorize(input(origin: origin)).allowed,
        isFalse,
        reason: 'Origin $origin must be rejected',
      );
    }
  });

  test('rejects cross-site fetch metadata', () {
    expect(policy.authorize(input(fetchSite: 'cross-site')).allowed, isFalse);
    expect(policy.authorize(input(fetchSite: 'same-origin')).allowed, isTrue);
  });
}
