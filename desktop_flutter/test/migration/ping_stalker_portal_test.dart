import 'dart:async';
import 'dart:io';

import 'package:desktop_flutter/backend/ping_stalker_portal.dart';
import 'package:test/test.dart';

void main() {
  const ping = PingStalkerPortal();

  test('ping_returnsSpecificEndpointParsedFromXpcomScript', () async {
    final account = _account('http://example.com/stalker_portal/c/');
    final endpoint = await ping.ping(
      account,
      sendRequest: (url, headers, method) async {
        expect(url, contains('xpcom.common.js'));
        expect(method, 'GET');
        return const StalkerPingResponse(
          statusCode: 200,
          body: "function x(){this.get_server_params=function(){var pattern='/c/';this.ajax_loader='/stalker_portal/server/load.php';};}",
        );
      },
    );
    expect(
      endpoint,
      'http://example.com/stalker_portal/c/stalker_portal/server/load.php',
    );
  });

  test(
    'ping_fallsBackToDefaultEndpointWhenXpcomFetchHasNetworkError',
    () async {
      final endpoint = await ping.ping(
        _account('demo.example/stalker_portal/c/'),
        sendRequest: (_, _, _) async => throw const SocketException('offline'),
      );
      expect(endpoint, 'http://demo.example/stalker_portal/server/load.php');
    },
  );

  test('ping_probesKnownPathsWhenXpcomScriptDoesNotResolveEndpoint', () async {
    final calls = <String>[];
    final endpoint = await ping.ping(
      _account('http://portal.example'),
      sendRequest: (url, headers, method) async {
        calls.add(url);
        if (url.contains('xpcom.common.js')) {
          return const StalkerPingResponse(statusCode: 200, body: 'not useful');
        }
        if (url.startsWith('http://portal.example/c/portal.php?')) {
          return const StalkerPingResponse(statusCode: 404, body: '');
        }
        if (url.startsWith(
          'http://portal.example/stalker_portal/c/portal.php?',
        )) {
          return const StalkerPingResponse(
            statusCode: 200,
            body: '{"js":{"token":"ok"}}',
          );
        }
        throw StateError('Unexpected URL: $url');
      },
    );
    expect(endpoint, 'http://portal.example/stalker_portal/c/portal.php');
    expect(calls, hasLength(3));
  });

  test('parsePortalApiServer_handlesPortalAndLoadPathFallbacks', () {
    expect(
      ping.parsePortalApiServer(
        "x='/custom/portal.php';",
        'http://example.com',
      ),
      'http://example.com/custom/portal.php',
    );
    expect(
      ping.parsePortalApiServer(
        "x='/alt/server/load.php';",
        'http://example.com',
      ),
      'http://example.com/alt/server/load.php',
    );
  });

  test('parsePortalApiServer_fallsBackToDefaultEndpointForInvalidData', () {
    expect(
      ping.parsePortalApiServer('bad', 'example.com/c/'),
      'http://example.com/server/load.php',
    );
  });

  test('privateHelpers_coverHandshakeAndNormalizationBranches', () {
    expect(ping.hasHandshakeToken('{"js":{"token":"abc"}}'), isTrue);
    expect(ping.hasHandshakeToken('{"token":"abc"}'), isTrue);
    expect(ping.hasHandshakeToken('not-json'), isFalse);
    expect(ping.hasHandshakeToken(''), isFalse);

    expect(ping.ensureAbsoluteUrl(''), 'http://');
    expect(ping.ensureAbsoluteUrl('demo.example'), 'http://demo.example');
    expect(
      ping.ensureAbsoluteUrl('http://demo.examplepath'),
      'http://demo.examplepath/',
    );
    expect(ping.combineUrlWithPath('http://base', '/path'), 'http://base/path');
    expect(ping.combineUrlWithPath('http://base', ''), 'http://base');
    expect(ping.isValidUrl('http://good.example/path'), isTrue);
    expect(ping.isValidUrl('bad value'), isFalse);
    expect(
      ping.getDefaultApiEndpoint('http://example.com/c/'),
      'http://example.com/server/load.php',
    );
    expect(
      ping.getDefaultApiEndpoint('example.com'),
      'http://example.comportal.php',
    );
    expect(
      ping.extractActiveAssignment(
        "this.get_server_params=function(){this.ajax_loader='/custom/portal.php';}",
        'this.ajax_loader=',
      ),
      "'/custom/portal.php'",
    );
    expect(
      ping.extractPortalParam(
        'broken',
        'this.portal_port=',
        'document.URL.replace(pattern,',
      ),
      isNull,
    );
  });

  test('privateHelpers_coverNetworkClassificationAndParsedServerAssignments', () {
    expect(ping.isNetworkFailure(const SocketException('down')), isTrue);
    expect(
      ping.isNetworkFailure(_WrappedFailure(TimeoutException('late'))),
      isTrue,
    );
    expect(ping.isNetworkFailure(ArgumentError('nope')), isFalse);
    expect(
      ping.rootCauseMessage(_UnknownHostFailure('root-cause')),
      'UnknownHostException: root-cause',
    );

    const script =
        "this.get_server_params=function(){this.ajax_loader='/stalker_portal/server/load.php';};";
    expect(
      ping.prepareServerUrl(script, 'http://demo.example/c/'),
      'http://demo.example/c/stalker_portal/server/load.php',
    );
    expect(
      ping.ensureAbsoluteServerUrl(
        '/stalker_portal/server/load.php',
        'http://demo.example/c/',
      ),
      'http://demo.example/c/stalker_portal/server/load.php',
    );
  });
}

StalkerPingAccount _account(String url) => StalkerPingAccount(
  url: url,
  macAddress: '00:11:22:33:44:55',
  timezone: 'Europe/London',
  httpMethod: 'GET',
);

class _UnknownHostFailure implements Exception {
  const _UnknownHostFailure(this.message);
  final String message;
}

class _WrappedFailure implements Exception {
  const _WrappedFailure(this.cause);
  final Object cause;
}
