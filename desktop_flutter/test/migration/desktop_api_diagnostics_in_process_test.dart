import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/backend/desktop_api_diagnostics_shelf_handler.dart';
import 'package:desktop_flutter/backend/desktop_api_gateway_http.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test(
    'health uses the injected Dart gateway without HTTP transport',
    () async {
      final client = UiptvApiClient(
        baseUrl: 'not-a-usable-transport',
        bearerToken: '',
        apiGatewayHandler: const DesktopApiV1GatewayHttpHandler(),
      );
      addTearDown(client.close);

      expect(await client.health(), {'status': 'ok', 'apiVersion': 'v1'});
    },
  );

  test('about and logs use the in-process diagnostics handler', () async {
    final diagnostics = DesktopApiDiagnosticsShelfHandler();
    diagnostics.appendAppLog('app log entry');
    diagnostics.appendWebLog('web log entry');
    final client = UiptvApiClient(
      baseUrl: 'not-a-usable-transport',
      bearerToken: '',
      diagnosticsHandler: diagnostics,
    );
    addTearDown(client.close);

    final about = await client.about();
    expect(about['vmName'], 'Dart VM');
    expect(await client.logs(), ['app log entry']);
    expect(await client.logs(web: true), ['web log entry']);
    await client.clearLogs(web: true);
    expect(await client.logs(web: true), isEmpty);
    expect(await client.logs(), ['app log entry']);
  });

  test(
    'remaining API calls use the mounted router without opening a socket',
    () async {
      final client = UiptvApiClient(
        baseUrl: 'not-a-usable-transport',
        bearerToken: 'desktop-token',
        inProcessHandler: (request) {
          expect(request.method, 'GET');
          expect(request.requestedUri.path, '/api/v1/settings');
          expect(request.headers['authorization'], 'Bearer desktop-token');
          return Response.ok(
            '{"languageLocale":"en-US"}',
            headers: const {'content-type': 'application/json'},
          );
        },
      );
      addTearDown(client.close);

      expect(await client.settings(), {'languageLocale': 'en-US'});
    },
  );
}
