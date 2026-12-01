import 'package:desktop_flutter/backend/desktop_external_playback_server.dart';
import 'package:shelf/shelf.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  test('servesInjectedHandlerOnLoopbackAndStops', () async {
    final server = DesktopExternalPlaybackServer(
      (request) => Response.ok('mounted:${request.requestedUri.path}'),
    );
    expect(await server.start(port: 0), isTrue);
    expect(await server.start(port: 0), isFalse);
    expect(server.baseUrl, startsWith('http://127.0.0.1:'));
    final client = http.Client();
    try {
      final response = await client.get(Uri.parse('${server.baseUrl}/health'));
      expect(response.statusCode, 200);
      expect(response.body, 'mounted:/health');
    } finally {
      client.close();
      await server.stop();
    }
    expect(server.isRunning, isFalse);
  });
}
