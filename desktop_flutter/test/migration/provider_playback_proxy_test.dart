import 'dart:math';

import 'package:desktop_flutter/backend/http_proxy_stream_server.dart';
import 'package:desktop_flutter/backend/provider_playback_proxy.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('provider target stays server-side behind a random opaque token', () {
    final proxy = ProviderPlaybackProxy(
      proxy: HttpProxyStreamServer(),
      random: _FixedRandom(),
    );
    const target = 'https://provider.test/live/user-secret/password-secret/7.ts';

    final token = proxy.issue(target);

    expect(token, isNot(contains('user-secret')));
    expect(token, isNot(contains('password-secret')));
    expect(token, hasLength(43));
  });

  test('unknown and expired opaque tokens cannot retrieve a provider target', () async {
    var now = DateTime.utc(2026, 12, 1);
    final proxy = ProviderPlaybackProxy(
      proxy: HttpProxyStreamServer(),
      clock: () => now,
      tokenLifetime: const Duration(seconds: 1),
      random: _FixedRandom(),
    );
    final token = proxy.issue('https://provider.test/live/a/b/1.ts');
    now = now.add(const Duration(seconds: 2));

    final expired = await proxy.handle(
      Request('GET', Uri.parse('http://localhost/provider-playback/$token')),
    );
    final unknown = await proxy.handle(
      Request('GET', Uri.parse('http://localhost/provider-playback/not-a-token')),
    );

    expect(expired.statusCode, 404);
    expect(unknown.statusCode, 404);
  });

  test('provider playback rejects unsupported methods before proxying', () async {
    final proxy = ProviderPlaybackProxy(proxy: HttpProxyStreamServer());
    final response = await proxy.handle(
      Request('POST', Uri.parse('http://localhost/provider-playback/anything')),
    );
    expect(response.statusCode, 405);
    expect(response.headers['allow'], 'GET, HEAD, OPTIONS');
  });
}

class _FixedRandom implements Random {
  @override
  bool nextBool() => true;

  @override
  double nextDouble() => 0.5;

  @override
  int nextInt(int max) => max ~/ 2;
}
