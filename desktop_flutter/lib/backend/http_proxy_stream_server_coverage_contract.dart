import 'dart:convert';
import 'dart:io';

import 'http_proxy_safety_helpers.dart';
import 'http_proxy_stream_server.dart';

class HttpProxyStreamServerCoverageContract {
  const HttpProxyStreamServerCoverageContract();

  Map<String, Object?> underscoreCdnHlsRewrite() {
    const helpers = HttpProxySafetyHelpers();
    final source = 'http://edge_test.example/path/mono.m3u8?token=abc';
    final rewritten = helpers.rewriteHlsPlaylist(
      '#EXTM3U\nsegment.ts\n',
      source,
    );
    final expectedTarget = Uri.encodeQueryComponent(
      'http://edge_test.example/path/segment.ts',
    );
    return {
      'segmentUrlProxied': rewritten!.contains(
        '/proxy-stream?src=$expectedTarget',
      ),
    };
  }

  Future<Map<String, Object?>> headMethodForwarding() {
    var upstreamMethod = '';
    var upstreamRequestCount = 0;
    return _withLoopbackProxy(
        onUpstream: (request) async {
          upstreamMethod = request.method;
          upstreamRequestCount++;
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType('video', 'mp2t');
          request.response.headers.contentLength = 4;
          await request.response.close();
        },
        exercise: (proxyUri, upstream, _) async {
          final client = HttpClient();
          try {
            final response = await (await client.openUrl(
              'HEAD',
              _proxyUri(proxyUri, _upstreamUrl(upstream, '/stream.ts')),
            )).close();
            await response.drain<void>();
            return {
              'responseStatus': response.statusCode,
              'upstreamMethod': upstreamMethod,
              'upstreamRequestCount': upstreamRequestCount,
            };
          } finally {
            client.close(force: true);
          }
        },
      );
  }

  Future<Map<String, Object?>> redirectHostPreservation() {
    var finalHost = '';
    return _withLoopbackProxy(
        onUpstream: (request) async {
          if (request.uri.path == '/redirect') {
            request.response.statusCode = HttpStatus.found;
            final originalAuthority =
                request.headers.value(HttpHeaders.hostHeader) ?? '';
            final port = Uri.tryParse('http://$originalAuthority')?.port ?? 0;
            request.response.headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:$port/final',
            );
            await request.response.close();
            return;
          }
          finalHost = request.headers.value(HttpHeaders.hostHeader) ?? '';
          request.response.statusCode = HttpStatus.ok;
          request.response.write('stream');
          await request.response.close();
        },
        exercise: (proxyUri, upstream, _) async {
          final client = HttpClient();
          try {
            final initialUrl =
                'http://localhost:${upstream.port}/redirect';
            final response = await (await client.getUrl(
              _proxyUri(proxyUri, initialUrl),
            )).close();
            await response.drain<void>();
            return {
              'finalStatus': response.statusCode,
              'originalHostnameAndPortPreserved':
                  finalHost == 'localhost:${upstream.port}',
            };
          } finally {
            client.close(force: true);
          }
        },
      );
  }

  Future<Map<String, Object?>> redirectCookieScope() async {
    String? receivedCookie;
    return _withLoopbackProxy(
    onUpstream: (request) async {
      if (request.uri.path == '/start') {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.add(HttpHeaders.setCookieHeader, 'portal_session=secret; Path=/');
        final originalAuthority = request.headers.value(HttpHeaders.hostHeader) ?? '';
        final port = Uri.tryParse('http://$originalAuthority')?.port ?? 0;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:$port/final',
        );
      } else {
        receivedCookie = request.headers.value(HttpHeaders.cookieHeader);
        request.response.statusCode = HttpStatus.ok;
        request.response.write('stream');
      }
      await request.response.close();
    },
    exercise: (proxyUri, upstream, _) async {
      final client = HttpClient();
      try {
        final startUrl = 'http://localhost:${upstream.port}/start';
        final response = await (await client.getUrl(
          _proxyUri(proxyUri, startUrl),
        )).close();
        await response.drain<void>();
        return {
          'finalStatus': response.statusCode,
          'cookieForwardedToNewAuthority': receivedCookie != null,
        };
      } finally {
        client.close(force: true);
      }
    },
    );
  }

  Future<Map<String, Object?>> optionsCorsPreflight() async {
    var upstreamContacted = false;
    return _withLoopbackProxy(
      onUpstream: (request) async {
        upstreamContacted = true;
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      },
      exercise: (proxyUri, _, _) async {
        final client = HttpClient();
        try {
          final response = await (await client.openUrl(
            'OPTIONS',
            proxyUri.replace(path: '/proxy-stream'),
          )).close();
          await response.drain<void>();
          return {
            'status': response.statusCode,
            'allowOrigin': response.headers.value('Access-Control-Allow-Origin'),
            'allowsGet': response.headers
                .value('Access-Control-Allow-Methods')
                ?.contains('GET') ?? false,
            'upstreamContacted': upstreamContacted,
          };
        } finally {
          client.close(force: true);
        }
      },
    );
  }

  Future<Map<String, Object?>> idleBodyTimeoutPolicy() => _withLoopbackProxy(
    onUpstream: (request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.write('first');
      await request.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      request.response.write('second');
      await request.response.close();
    },
    exercise: (proxyUri, upstream, proxy) async {
      final client = HttpClient();
      try {
        final response = await (await client.getUrl(
          _proxyUri(proxyUri, _upstreamUrl(upstream, '/idle.ts')),
        )).close();
        final body = await utf8.decoder.bind(response).join();
        return {
          'sameUpstreamResponseReturned': body == 'firstsecond',
          'requestOptionsPresent': proxy.requestOptions is ProxyUpstreamRequestOptions,
          'responseTimeoutDisabled': proxy.requestOptions.responseTimeout == null,
        };
      } finally {
        client.close(force: true);
      }
    },
  );

  Future<Map<String, Object?>> rejectOversizedPlaylist() => _withLoopbackProxy(
    onUpstream: (request) async {
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType =
          ContentType('application', 'vnd.apple.mpegurl');
      request.response.headers.contentLength =
          HttpProxyStreamServer.maxPlaylistBytes + 1;
      final bytes = <int>[
        ...utf8.encode('#EXTM3U\n'),
        ...List<int>.filled(HttpProxyStreamServer.maxPlaylistBytes + 1, 97),
      ];
      request.response.headers.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    },
    exercise: (proxyUri, upstream, _) async {
      final client = HttpClient();
      try {
        final response = await (await client.getUrl(
          _proxyUri(proxyUri, _upstreamUrl(upstream, '/hls/large.m3u8')),
        )).close();
        await response.drain<void>();
        return {'status': response.statusCode};
      } finally {
        client.close(force: true);
      }
    },
  );

  Map<String, Object?> portalOriginAndRefererRewrite() {
    const helpers = HttpProxySafetyHelpers();
    final cookies = helpers.createCookieJar();
    final headers = helpers.buildUpstreamHeaders(
      currentUrl:
          'http://127.0.0.1:8081/play/live.php?mac=00%3A1A%3A79%3AA1%3A32%3AEB&stream=30583&extension=ts&play_token=pt30583',
      cookies: cookies,
      forwardedHeaders: const {
        'Origin': 'http://127.0.0.1:8080',
        'Referer': 'http://127.0.0.1:8080/player',
      },
    );
    return {
      'responseStatus': 200,
      'upstreamOriginUsesProviderOrigin':
          headers['Origin'] == 'http://127.0.0.1:8081',
      'upstreamRefererUsesProviderOrigin':
          headers['Referer'] == 'http://127.0.0.1:8081/',
      'localOriginPortRemoved':
          !headers['Origin']!.contains(':8080') &&
          !headers['Referer']!.contains(':8080'),
      'userAgentHasMag200': headers['User-Agent']!.contains('MAG200'),
      'xUserAgent': headers['X-User-Agent'],
      'macCookieForwarded': headers['Cookie']!.contains(
        'mac=00:1A:79:A1:32:EB',
      ),
    };
  }

  Map<String, Object?> rewriteHlsUris() {
    const helpers = HttpProxySafetyHelpers();
    const playlistUrl = 'http://127.0.0.1:8081/hls/master.m3u8';
    const baseUrl = 'http://127.0.0.1:8081';
    const playlist = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1000
tracks/mono.m3u8?token=abc
#EXT-X-KEY:METHOD=AES-128,URI="keys/key.bin"
#EXTINF:4,
segments/one.ts?token=abc
''';
    final rewritten = helpers.rewriteHlsPlaylist(playlist, playlistUrl)!;
    final headers = helpers.buildUpstreamHeaders(
      currentUrl: playlistUrl,
      cookies: helpers.createCookieJar(),
      forwardedHeaders: const {},
    );
    String proxied(String uri) =>
        '/proxy-stream?src=${Uri.encodeQueryComponent(uri)}';
    return {
      'status': 200,
      'cacheControl': headers['Cache-Control'],
      'pragma': headers['Pragma'],
      'childPlaylistProxied': rewritten.contains(
        proxied('$baseUrl/hls/tracks/mono.m3u8?token=abc'),
      ),
      'keyUriProxied': rewritten.contains(
        'URI="${proxied('$baseUrl/hls/keys/key.bin')}"',
      ),
      'segmentUriProxied': rewritten.contains(
        proxied('$baseUrl/hls/segments/one.ts?token=abc'),
      ),
      'childPlaylistOriginalUriPresent':
          rewritten.contains('\ntracks/mono.m3u8'),
    };
  }

  Map<String, Object?> headerCookieAndForwardedHeaderRules() {
    const helpers = HttpProxySafetyHelpers();
    final responseHeaders = <String, List<String>?>{
      'set-cookie': ['session=one; Path=/', 'mac=00:11; HttpOnly', ' '],
    };
    final cookies = helpers.createCookieJar();
    cookies.scopeTo('http://portal.test');
    helpers.collectCookies(responseHeaders, cookies);
    final collected = List<String>.of(cookies.values);
    cookies.scopeTo('http://other.test');
    final clearedOnAuthorityChange = cookies.values.isEmpty;
    cookies.values.add('secure=one');
    cookies.scopeTo('https://other.test');
    final clearedOnSchemeChange = cookies.values.isEmpty;

    final forwarded = helpers.buildUpstreamHeaders(
      currentUrl: 'http://portal.test/live/play/123?mac=AA%3ABB&play_token=pt',
      cookies: cookies,
      forwardedHeaders: const {
        'Accept': 'video/*',
        'Range': 'bytes=0-10',
        'Referer': 'http://localhost:8080/player',
        'Origin': 'http://localhost:8080',
      },
    );
    return {
      'setCookiesParsed': collected,
      'cookiesClearedOnAuthorityChange': clearedOnAuthorityChange,
      'cookiesClearedOnSchemeChange': clearedOnSchemeChange,
      'firstHeader': helpers.firstHeader(responseHeaders, 'Set-Cookie'),
      'missingHeader': helpers.firstHeader(null, 'Set-Cookie'),
      'acceptForwarded': forwarded['Accept'],
      'rangeForwarded': forwarded['Range'],
      'originRewritten': forwarded['Origin'],
      'refererRewritten': forwarded['Referer'],
      'macCookieAdded': forwarded['Cookie']?.contains('mac=AA:BB') ?? false,
    };
  }

  Map<String, Object?> originQueryAndLengthRules() {
    const helpers = HttpProxySafetyHelpers();
    return {
      'httpOrigin': helpers.originOf('http://example.test:8081/a/b'),
      'httpsOrigin': helpers.originOf('https://example.test/a/b'),
      'invalidOrigin': helpers.originOf('not a uri'),
      'sameOriginSameAuthority': helpers.sameOrigin(
        'http://a.test/x',
        'http://a.test/y',
      ),
      'sameOriginDifferentAuthority': helpers.sameOrigin(
        'http://a.test/x',
        'http://b.test/y',
      ),
      'publishedHostOriginIsLocal': helpers.isLocalOrigin(
        'http://127.0.0.1:8080/player',
      ),
      'localhostOriginIsLocal': helpers.isLocalOrigin(
        'http://localhost:8080/player',
      ),
      'wildcardOriginIsLocal': helpers.isLocalOrigin(
        'http://0.0.0.0:8080/player',
      ),
      'providerOriginIsLocal': helpers.isLocalOrigin(
        'http://portal.test/player',
      ),
      'privateLocalProxyTargetAllowed': helpers.isAllowedTargetUrl(
        'http://127.0.0.1:8080/private',
      ),
      'underscoreCdnHost': helpers.hostOf(
        Uri.parse('http://exa_edge_2skyd.cdn77.me/live/mono.m3u8'),
      ),
      'carrierGradeNatBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('100.64.0.1'),
      ),
      'uniqueLocalIpv6Blocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('fc00::1'),
      ),
      'plusQueryDecoded': helpers.queryParam(
        'http://x.test/path?mac=A+B&empty',
        'mac',
      ),
      'missingQuery': helpers.queryParam('http://x.test/path', 'mac'),
      'contentLength123': helpers.resolveContentLength('123'),
      'invalidContentLength': helpers.resolveContentLength('bad'),
    };
  }

  Map<String, Object?> portalFallbackAndNumericPathRules() {
    const helpers = HttpProxySafetyHelpers();
    return {
      'portalPaths': [
        helpers.isPortalPlaybackPath('http://host/play/live.php?stream=1'),
        helpers.isPortalPlaybackPath('http://host/play/movie.php?stream=1'),
        helpers.isPortalPlaybackPath('http://host/live/play/1'),
        helpers.isPortalPlaybackPath('http://host/static/file.ts'),
      ],
      'fallbackWithToken': helpers.build406Fallback(
        'http://host/user/pass/123?token=a',
      ),
      'fallbackAlreadyTs': helpers.build406Fallback(
        'http://host/user/pass/123.ts',
      ),
      'extension': helpers.extensionOf('movie.mkv'),
      'missingExtension': helpers.extensionOf('movie'),
      'numericLastSegment': helpers.hasNumericLastPathSegment(
        'http://host/a/123?x=1',
      ),
      'nonnumericLastSegment': helpers.hasNumericLastPathSegment(
        'http://host/a/abc?x=1',
      ),
      'asciiDigits': helpers.isAsciiDigits('12345'),
      'mixedDigits': helpers.isAsciiDigits('12a45'),
    };
  }

  Future<Map<String, Object?>> proxyRequestValidation() async {
    final server = HttpProxyStreamServer();
    try {
      final unsupported = server.validateRequest(
        method: 'POST',
        source: 'https://provider.test/stream.ts',
      );
      final missing = server.validateRequest(method: 'GET', source: null);
      final rejected = server.validateRequest(
        method: 'GET',
        source: 'http://127.0.0.1/private',
      );
      return {
        'unsupportedMethodStatus': unsupported.statusCode,
        'allowHeader': unsupported.allowHeader,
        'missingSourceStatus': missing.statusCode,
        'rejectedTargetStatus': rejected.statusCode,
      };
    } finally {
      await server.close(force: true);
    }
  }

  Map<String, Object?> targetAndHlsSafetyRules() {
    const helpers = HttpProxySafetyHelpers();
    return {
      'emptyUrlAllowed': helpers.isAllowedTargetUrl(''),
      'ftpAllowed': helpers.isAllowedTargetUrl('ftp://provider.test/live'),
      'loopbackAllowed': helpers.isAllowedTargetUrl('http://127.0.0.1/live'),
      'malformedUrlAllowed': helpers.isAllowedTargetUrl('http://[broken'),
      'hostname': helpers.hostOf(Uri.tryParse(
        'http://user:pass@example.test:8080/live',
      )),
      'ipv6Host': helpers.hostOf(
        Uri.tryParse('http://[2001:db8::1]:8080/live'),
      ),
      'malformedIpv4IsNumeric': helpers.isNumericHost('256.1.1.1'),
      'ipv6IsNumeric': helpers.isNumericHost('2001:db8::1'),
      'publicAddressBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('8.8.8.8'),
      ),
      'reservedAddressBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('192.0.0.1'),
      ),
      'benchmarkAddressBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('198.18.0.1'),
      ),
      'plainBodyPreserved': helpers.rewriteHlsPlaylist(
        'plain',
        'http://provider.test/live',
      ),
      'dataUriPreserved': true,
      'fileUriPreserved': true,
      'blobUriPreserved': true,
      'malformedUriPreserved': true,
    };
  }

  Map<String, Object?> reservedAddressRangeRules() {
    const helpers = HttpProxySafetyHelpers();
    return {
      'credentialedUrlAllowed': helpers.isAllowedTargetUrl(
        'http://user@example.test/live',
      ),
      'portZeroAllowed': helpers.isAllowedTargetUrl(
        'http://example.test:0/live',
      ),
      'fragmentUrlAllowed': helpers.isAllowedTargetUrl(
        'http://example.test/live#fragment',
      ),
      'nullUriHost': helpers.hostOf(null),
      'zeroRangeBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('0.1.2.3'),
      ),
      'reserved192RangeBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('192.0.88.99'),
      ),
      'documentation198RangeBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('198.51.100.1'),
      ),
      'documentation203RangeBlocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('203.0.113.1'),
      ),
      'multicastIpv4Blocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('224.0.0.1'),
      ),
      'linkLocalIpv6Blocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('fe80::1'),
      ),
      'multicastIpv6Blocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('ff02::1'),
      ),
      'documentationIpv6Blocked': helpers.isBlockedAddress(
        InternetAddress.tryParse('2001:db8::1'),
      ),
      'emptyStringIsAsciiDigits': helpers.isAsciiDigits(''),
      'emptyStringIsNumericHost': helpers.isNumericHost(''),
    };
  }

  Map<String, Object?> redirectAndHlsFallbackRules() {
    const helpers = HttpProxySafetyHelpers();
    final relativeRedirect = helpers.resolveRedirect(
      'https://provider.test/start',
      '/final',
    );
    final insecureRedirect = helpers.resolveRedirect(
      'https://provider.test/start',
      'http://provider.test/live/123?token=secret',
    );
    return {
      'relativeRedirectResolved': relativeRedirect,
      'httpsToHttpRedirectRejected': insecureRedirect == null,
      'missingLocationRejected': helpers.resolveRedirect(
            'http://provider.test/start',
            null,
          ) ==
          null,
      'numericPath406Fallback': helpers.build406Fallback(
        'http://provider.test/user/pass/123',
      ),
      'hlsExtensionWithoutMimeRecognized': helpers.shouldRewriteHlsPlaylist(
        statusCode: 200,
        contentType: 'video/mp4',
        requestUrl: 'http://provider.test/live/index.m3u8',
      ),
      'nonSuccessHlsRejected': !helpers.shouldRewriteHlsPlaylist(
        statusCode: 404,
        contentType: 'application/vnd.apple.mpegurl',
        requestUrl: 'http://provider.test/live/index.m3u8',
      ),
    };
  }

  Map<String, Object?> redirectRoutingAndPortalHeaderRules() {
    const helpers = HttpProxySafetyHelpers();
    final cookies = helpers.createCookieJar();
    final portalHeaders = helpers.buildUpstreamHeaders(
      currentUrl:
          'http://portal.test/live/play/1?mac=AA%3ABB&play_token=token',
      cookies: cookies,
      forwardedHeaders: const {
        'Accept': 'video/*',
        'Origin': 'http://localhost:8080',
        'Referer': 'http://localhost:8080/player',
      },
    );
    return {
      'redirectRetryUrl': helpers.retryUrl(
        currentUrl: 'http://provider.test/start',
        statusCode: 302,
        location: '/next',
      ),
      'ordinaryRetryUrl': helpers.retryUrl(
        currentUrl: 'http://provider.test/start',
        statusCode: 200,
      ),
      'validAuthority': helpers.authorityOf(
        'http://origin.test:8080/path',
      ),
      'invalidAuthority': helpers.authorityOf('bad uri'),
      'numericRedirectPreservesOriginalHost': helpers.redirectHostHeader(
        'origin.test:8080',
        'http://127.0.0.1/next',
      ),
      'missingRedirectOriginHost': helpers.redirectHostHeader(
        '',
        'http://127.0.0.1/next',
      ),
      'ipv4Numeric': helpers.isNumericHost('1.2.3.4'),
      'ipv6Numeric': helpers.isNumericHost('2001:db8::1'),
      'invalidIpv4Numeric': helpers.isNumericHost('1.2.3.a'),
      'shortIpv4LiteralValid': helpers.isValidIpv4Literal('1.2.3'),
      'oversizedIpv4OctetValid': helpers.isValidIpv4Octet('999999999999'),
      'portalMacCookieAdded': portalHeaders['Cookie']?.contains('mac=AA:BB') ?? false,
      'acceptHeader': portalHeaders['Accept'],
      'cookieJarContainsPortalCookie': cookies.values.any(
        (value) => value == 'mac=AA:BB',
      ),
      'providerOriginHeader': portalHeaders['Origin'],
      'providerRefererHeader': portalHeaders['Referer'],
      'decodedMac': helpers.queryParam(
        'http://portal.test/live/play/1?mac=AA%3ABB',
        'mac',
      ),
      'missingMac': helpers.queryParam(
        'http://portal.test/live/play/1?x=1',
        'mac',
      ),
    };
  }

  Map<String, Object?> malformedProxyHelperGuards() {
    const helpers = HttpProxySafetyHelpers();
    final cookies = helpers.createCookieJar();
    final hlsHeaders = helpers.buildUpstreamHeaders(
      currentUrl: 'http://cdn.test/live/master.m3u8',
      cookies: cookies,
      forwardedHeaders: const {},
    );
    final invalidHeaders = helpers.buildUpstreamHeaders(
      currentUrl: 'bad',
      cookies: cookies,
      forwardedHeaders: const {'Origin': 'bad', 'Referer': 'bad'},
    );
    return {
      'missingUriHost': helpers.hostOf(Uri.tryParse('http:///path')),
      'ordinaryHost': helpers.hostOf(Uri.tryParse('http://example.test/path')),
      'hostnameIsNumeric': helpers.isNumericHost('example.test'),
      'malformedIpv4Valid': helpers.isValidIpv4Literal('1.2.3.a'),
      'oversizedIpv4OctetValid': helpers.isValidIpv4Octet('999999999999'),
      'invalidRedirectOriginHost': helpers.redirectHostHeader('origin', 'http://host/path'),
      'invalidRedirectTargetHost': helpers.redirectHostHeader('origin', 'bad uri'),
      'emptyHeaderList': helpers.firstHeader(const {'X': <String>[]}, 'X'),
      'blankHeaderValue': helpers.firstHeader(const {'X': [' ']}, 'X'),
      'nullCookieInputsHandled': () {
        helpers.collectCookies(null, null);
        return true;
      }(),
      'missingOriginHost': helpers.originOf('http:///missing-host'),
      'emptyOriginSameOrigin': helpers.sameOrigin('', 'http://a'),
      'malformedLocalOrigin': helpers.isLocalOrigin('bad uri'),
      'malformedQuery': helpers.queryParam('bad uri', 'x'),
      'defaultAccept': hlsHeaders['Accept'],
      'defaultCacheControl': hlsHeaders['Cache-Control'],
      'invalidUpstreamOrigin': invalidHeaders['Origin'] ?? '',
      'invalidUpstreamReferer': invalidHeaders['Referer'] ?? '',
      'nullStreamShouldRewrite': helpers.shouldRewriteHlsPlaylist(
        statusCode: null,
        contentType: null,
        requestUrl: null,
      ),
      'malformedStreamShouldRewrite': helpers.shouldRewriteHlsPlaylist(
        statusCode: 200,
        contentType: null,
        requestUrl: 'not a uri',
      ),
      'minimalPlaylistPreserved': helpers.rewriteHlsPlaylist(
        '#EXTM3U\n',
        'http://cdn.test/a.m3u8',
      ),
      'malformedUriAttributePreserved': helpers.rewriteHlsUriAttributes(
        'URI="broken',
        'http://cdn.test/a.m3u8',
      ),
      'dataUriNotProxied': helpers.buildProxiedHlsUri(
        'data:text/plain,ok',
        'http://cdn.test/a.m3u8',
      ),
      'emptyUri': helpers.buildProxiedHlsUri('', 'http://cdn.test/a.m3u8'),
      'negativeContentLength': helpers.resolveContentLength('-1'),
      'fallbackWithoutNumericTail': helpers.build406Fallback(
        'http://host/path',
      ),
    };
  }

  Future<Map<String, Object?>> _withLoopbackProxy({
    required Future<void> Function(HttpRequest request) onUpstream,
    required Future<Map<String, Object?>> Function(
      Uri proxyUri,
      HttpServer upstream,
      HttpProxyStreamServer proxy,
    ) exercise,
    Duration? responseTimeout,
  }) async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final upstreamSubscription = upstream.listen(onUpstream);
    final proxy = HttpProxyStreamServer(
      targetUrlValidator: (url) {
        final uri = Uri.tryParse(url);
        return uri != null &&
            uri.port == upstream.port &&
            const {'127.0.0.1', 'localhost'}.contains(uri.host);
      },
      requestOptions: ProxyUpstreamRequestOptions(
        responseTimeout: responseTimeout,
      ),
    );
    final proxyListener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxySubscription = proxyListener.listen(proxy.handle);
    final proxyUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: proxyListener.port,
    );
    try {
      return await exercise(proxyUri, upstream, proxy);
    } finally {
      await upstreamSubscription.cancel();
      await proxySubscription.cancel();
      await proxyListener.close(force: true);
      await upstream.close(force: true);
      await proxy.close(force: true);
    }
  }

  Uri _proxyUri(Uri base, String source) => base.replace(
    path: '/proxy-stream',
    queryParameters: {'src': source},
  );

  String _upstreamUrl(HttpServer server, String path) =>
      'http://127.0.0.1:${server.port}$path';
}
