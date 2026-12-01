import 'dart:async';

import 'package:desktop_flutter/backend/http_util_contract.dart';
import 'package:desktop_flutter/backend/reload_request_scope.dart';
import 'package:test/test.dart';

void main() {
  const http = HttpUtilContract();

  test('pinnedStreamSupportsProviderHostnamesWithUnderscores', () async {
    HttpUtilRequest? captured;
    final response = await http.openStreamPinned(
      'http://edge_test.invalid:8765/mono.m3u8',
      validatedAddresses: const ['127.0.0.1'],
      transport: (request, addresses) async {
        captured = request;
        expect(addresses, ['127.0.0.1']);
        return const HttpUtilResult(
          method: 'GET',
          finalUri: 'http://edge_test.invalid:8765/mono.m3u8',
          statusCode: 200,
          body: '#EXTM3U\nsegment.ts\n',
          requestHeaders: {},
          responseHeaders: {},
        );
      },
    );
    expect(response.statusCode, 200);
    expect(response.body, startsWith('#EXTM3U'));
    expect(captured!.uri.host, 'edge_test.invalid');
    expect(captured!.headers['Host'], 'edge_test.invalid:8765');
  });

  test(
    'formatHttpLog_redactsSensitiveHeadersAndFormatsEmptyBinaryAndParams',
    () {
      final response = HttpUtilResult(
        method: 'post',
        finalUri: 'http://example.test/final?sessionId=sync-id&username=alice&token=secret&visible=yes',
        statusCode: 200,
        body: 'abc\u0000def',
        requestHeaders: {
          'Authorization': ['secret'],
          'X-UIPTV-Remote-Sync-Secret': ['transfer-secret'],
          'X-Test': ['visible'],
        },
        responseHeaders: {
          'Set-Cookie': ['cookie'],
          'Content-Type': ['text/plain'],
        },
      );

      final log = http.formatHttpLog(
        'http://example.test/original',
        response,
        const {'b': '2', 'password': 'secret', 'a': '1'},
      );

      expect(
        log,
        contains(
          'HTTP post http://example.test/final?sessionId=<redacted>&username=<redacted>&token=<redacted>&visible=yes',
        ),
      );
      expect(log, contains('Status: 200'));
      expect(log, contains('Authorization: <redacted>'));
      expect(log, contains('X-UIPTV-Remote-Sync-Secret: <redacted>'));
      expect(log, contains('Set-Cookie: <redacted>'));
      expect(log, contains('a="1"'));
      expect(log, contains('password="<redacted>"'));
      expect(log, isNot(contains('alice')));
      expect(log, isNot(contains('secret')));
      expect(log, isNot(contains('transfer-secret')));
      expect(log, contains('<binary'));
      expect(
        http.formatHttpLog('url', null, const {}),
        'HTTP request log unavailable: response was null',
      );
    },
  );

  test('sanitizeUrlForLog_redactsCredentialsAndSensitiveQueryValues', () {
    expect(
      http.sanitizeUrlForLog(
        'https://alice:password@example.test/live?mac=00:11&play-token=abc&stream=7',
      ),
      'https://<redacted>@example.test/live?mac=<redacted>&play-token=<redacted>&stream=7',
    );
  });

  test('requestOptionsAndPrivateFormattingHelpers_coverFallbackBranches', () {
    final defaults = HttpUtilRequestOptions.defaults();
    expect(defaults.followRedirects, isTrue);
    expect(defaults.readBody, isTrue);
    expect(defaults.connectTimeoutSeconds, isNull);

    const custom = HttpUtilRequestOptions(
      followRedirects: false,
      readBody: false,
      connectTimeoutSeconds: 1,
      connectionRequestTimeoutSeconds: 2,
      responseTimeoutSeconds: 3,
    );
    expect(custom.followRedirects, isFalse);
    expect(custom.readBody, isFalse);
    expect(custom.connectTimeoutSeconds, 1);
    expect(custom.connectionRequestTimeoutSeconds, 2);
    expect(custom.responseTimeoutSeconds, 3);
    expect(custom.responseTimeoutDisabled, isFalse);
    expect(custom.maxBodyChars, 0);
    expect(custom.withMaxBodyChars(1024).maxBodyChars, 1024);
    expect(custom.withMaxBodyChars(1024).responseTimeoutDisabled, isFalse);

    final config = http.buildRequestConfig(custom);
    expect(config.redirectsEnabled, isFalse);
    expect(config.connectTimeoutSeconds, 1);
    expect(config.connectionRequestTimeoutSeconds, 2);
    expect(config.responseTimeoutSeconds, 3);

    final streaming = HttpUtilRequestOptions.streamingProxy();
    expect(streaming.followRedirects, isFalse);
    expect(streaming.readBody, isTrue);
    expect(streaming.responseTimeoutDisabled, isTrue);
    expect(http.buildRequestConfig(streaming).responseTimeoutDisabled, isTrue);

    expect(http.safeMethod(' '), 'GET');
    expect(http.safeMethod(' post '), 'POST');
    expect(
      http.toSafeUri(''),
      Uri.parse('http://localhost/empty-url-fallback'),
    );
    expect(http.quote(null), '""');
    expect(http.nonBlank('', 'fallback'), 'fallback');
  });

  test(
    'cancellableFuture_cancelsDelegateWhetherAssignedBeforeOrAfterCancellation',
    () {
      final lateDelegate = _FakeCancelable();
      final cancelledBeforeAssignment = HttpUtilCancellableFuture<String>();
      expect(cancelledBeforeAssignment.cancel(true), isTrue);
      cancelledBeforeAssignment.setDelegate(lateDelegate);
      expect(lateDelegate.cancelled, isTrue);

      final earlyDelegate = _FakeCancelable();
      final cancelledAfterAssignment = HttpUtilCancellableFuture<String>();
      cancelledAfterAssignment.setDelegate(earlyDelegate);
      expect(cancelledAfterAssignment.cancel(true), isTrue);
      expect(earlyDelegate.cancelled, isTrue);
    },
  );

  test('requestAndResponseHelpers_coverBodiesHeadersAndFallbackUris', () {
    final withoutContentType = http.buildRequest(
      'http://example.test/path',
      const {'X-Test': 'value'},
      'post',
      'a=1',
      HttpUtilRequestOptions.defaults(),
    );
    expect(withoutContentType.method, 'POST');
    expect(
      withoutContentType.headers['Content-Type'],
      'application/x-www-form-urlencoded',
    );
    expect(withoutContentType.headers['X-Test'], 'value');

    final withContentType = http.buildRequest(
      'http://example.test/path',
      const {'content-type': 'application/json'},
      null,
      '{}',
      null,
    );
    expect(withContentType.method, 'GET');
    expect(withContentType.headers['Content-Type'], 'application/json');

    expect(
      http.toSafeUri('http://example.test/path?a=b|c').toString(),
      'http://example.test/path?a=b%7Cc',
    );
    expect(
      http.toSafeUri(' http://example.test/path ').toString(),
      'http://example.test/path',
    );
    expect(http.safeMethod(null), 'GET');
    expect(http.resolveTimeoutSeconds(9, 2), 9);
    expect(http.resolveTimeoutSeconds(0, 2), 2);
    expect(http.readBoundedResponseBody('small body', 100), 'small body');
    expect(
      () => http.readBoundedResponseBody('too long', 3),
      throwsA(isA<ReloadRequestLimitExceeded>()),
    );
    expect(http.readResponseBody(null, HttpUtilRequestOptions.defaults()), '');
    expect(
      http.readResponseBody(
        'ignored',
        const HttpUtilRequestOptions(readBody: false),
      ),
      '',
    );
    expect(
      http.headersToMap(const [
        HttpUtilHeader('X-Test', 'one'),
        HttpUtilHeader('X-Test', 'two'),
      ])['X-Test'],
      ['one', 'two'],
    );
  });

  test('urlAndBodyFormatting_handlesMalformedInputsAndEmptyValues', () {
    expect(http.sanitizeUrlForLog('http://[broken'), '<unparseable-url>');
    expect(http.abbreviateBody(' '), '<empty>');
    expect(http.abbreviateBody(null), '<empty>');
    expect(http.quote(null), '""');
    expect(http.nonBlank(null, 'fallback'), 'fallback');
    expect(http.isSensitiveHeader(null), isFalse);
    expect(http.isSensitiveHeader('COOKIE'), isTrue);
    expect(http.isSensitiveQueryKey(null), isFalse);
    expect(http.isSensitiveQueryKey('play-token'), isTrue);
  });
}

class _FakeCancelable implements HttpUtilCancellationDelegate {
  bool cancelled = false;

  @override
  bool cancel(bool mayInterruptIfRunning) {
    cancelled = true;
    return true;
  }
}
