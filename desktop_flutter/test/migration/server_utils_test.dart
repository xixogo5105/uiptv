import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_flutter/backend/server_utils.dart';
import 'package:test/test.dart';

void main() {
  group('ServerUtilsTest', () {
    test('generatedResponsesDoNotAdvertiseCredentialsWithWildcardOrigin', () {
      final exchange = DesktopHttpExchange(
        requestTarget: '/json',
        method: 'GET',
      );
      DesktopServerUtils.generateJsonResponse(exchange, '{}');
      expect(exchange.responseHeaders['Access-Control-Allow-Origin'], '*');
      expect(
        exchange.responseHeaders['Access-Control-Allow-Credentials'],
        isNull,
      );
      expect(
        exchange.responseHeaders['Access-Control-Allow-Credentials-Header'],
        isNull,
      );
    });

    test('queryBodyAndJsonHelpers_handleEncodingAndEmptyLists', () {
      final exchange = DesktopHttpExchange(
        requestTarget: '/path?name=one%20two&empty=',
        method: 'POST',
        requestBody: Uint8List.fromList(utf8.encode('payload')),
      );

      expect(DesktopServerUtils.getParam(exchange, 'name'), 'one two');
      expect(DesktopServerUtils.getParam(exchange, 'empty'), '');
      expect(DesktopServerUtils.readRequestBodyText(exchange), 'payload');
      expect(
        DesktopServerUtils.readRequestBodyBytes(
          DesktopHttpExchange(
            requestTarget: '/path',
            method: 'POST',
            requestBody: Uint8List.fromList(utf8.encode('payload')),
          ),
        ),
        [112, 97, 121, 108, 111, 97, 100],
      );
      expect(DesktopServerUtils.objectToJson([]), '[]');
      expect(
        DesktopServerUtils.objectToJson(['{"id":"1"}', '{"id":"2"}']),
        '[{"id":"1"},{"id":"2"}]',
      );
    });

    test('responseHelpers_writeHeadersBodiesAndMethodRejections', () {
      final json = DesktopHttpExchange(requestTarget: '/json', method: 'GET');
      DesktopServerUtils.writeJsonResponse(json, 201, '{"ok":true}');
      expect(json.responseCode, 201);
      expect(
        json.responseHeaders['Content-Type'],
        contains('application/json'),
      );
      expect(utf8.decode(json.responseBody), '{"ok":true}');

      final text = DesktopHttpExchange(requestTarget: '/text', method: 'GET');
      DesktopServerUtils.generateResponseText(text, 202, 'accepted');
      expect(text.responseCode, 202);
      expect(utf8.decode(text.responseBody), 'accepted');

      final binary = DesktopHttpExchange(requestTarget: '/bin', method: 'GET');
      DesktopServerUtils.writeBinaryResponse(
        binary,
        206,
        Uint8List.fromList([1, 2, 3]),
        'application/octet-stream',
      );
      expect(binary.responseCode, 206);
      expect(binary.responseBody, [1, 2, 3]);

      final ts = DesktopHttpExchange(requestTarget: '/video', method: 'GET');
      DesktopServerUtils.generateTs8Response(ts, 'ts-data', 'video.ts');
      expect(ts.responseCode, 200);
      expect(
        ts.responseHeaders['Content-Disposition'],
        'attachment; filename="video.ts"',
      );

      final rejected = DesktopHttpExchange(
        requestTarget: '/html',
        method: 'POST',
      );
      DesktopServerUtils.generateHtmlResponse(rejected, '<html></html>');
      expect(rejected.responseCode, 405);
      expect(rejected.responseHeaders['Allow'], 'GET');

      final html = DesktopHttpExchange(requestTarget: '/html', method: 'GET');
      const htmlBody = '<!doctype html><html><body>UIPTV</body></html>';
      DesktopServerUtils.generateHtmlResponse(html, htmlBody);
      expect(utf8.decode(html.responseBody), htmlBody);
    });

    test('requestAndFileHelpers_boundMemoryAndStreamFiles', () {
      final oversized = DesktopHttpExchange(
        requestTarget: '/body',
        method: 'POST',
        requestBody: Uint8List.fromList(utf8.encode('payload')),
      );
      expect(
        () => DesktopServerUtils.readRequestBodyBytes(oversized, 3),
        throwsA(isA<DesktopRequestBodyTooLargeException>()),
      );

      final directory = Directory.systemTemp.createTempSync(
        'uiptv-server-utils-',
      );
      final file = File('${directory.path}/download.bin');
      file.writeAsBytesSync([4, 5, 6, 7]);
      try {
        final response = DesktopHttpExchange(
          requestTarget: '/download',
          method: 'GET',
        );
        DesktopServerUtils.writeFileResponse(
          response,
          200,
          file.path,
          'application/octet-stream',
        );
        expect(response.responseCode, 200);
        expect(response.responseBody, [4, 5, 6, 7]);
        expect(
          response.responseHeaders['Content-Type'],
          'application/octet-stream',
        );
      } finally {
        directory.deleteSync(recursive: true);
      }
    });
  });
}
