import 'package:desktop_flutter/backend/desktop_stalker_player_service.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  test(
    'handshakes and resolves a live command with missing query values restored',
    () async {
      final captured = <(Uri, Map<String, String>, String, String?)>[];
      final service = DesktopStalkerPlayerService(
        timestampMilliseconds: () => 1234,
        send: (uri, headers, method, body) async {
          captured.add((uri, headers, method, body));
          if (uri.queryParameters['action'] == 'handshake') {
            return http.Response('{"js":{"token":"token-1"}}', 200);
          }
          return http.Response(
            '{"js":{"cmd":"http://media.test/live/7.ts?signature=fresh"}}',
            200,
          );
        },
      );

      final resolved = await service.resolve(
        account: {
          'url': 'http://portal.test/stalker_portal',
          'serverPortalUrl':
              'http://portal.test/stalker_portal/server/load.php',
          'macAddress': '00:11:22:33:44:55',
        },
        channel: {
          'channelId': '7',
          'cmd': 'http://portal.test/live?stream=7&token=original',
        },
        action: 'itv',
      );

      expect(captured, hasLength(2));
      expect(captured.first.$1.path, '/stalker_portal/server/load.php');
      expect(captured.last.$2['Authorization'], 'Bearer token-1');
      expect(captured.last.$1.queryParameters['action'], 'create_link');
      expect(captured.last.$1.queryParameters['cmd'], contains('stream=7'));
      expect(resolved, contains('signature=fresh'));
      expect(resolved, contains('token=original'));
    },
  );

  test(
    'series playback uses vod create_link and repairs stream placeholder',
    () async {
      final captured = <Uri>[];
      final service = DesktopStalkerPlayerService(
        timestampMilliseconds: () => 555,
        send: (uri, headers, method, body) async {
          captured.add(uri);
          if (uri.queryParameters['action'] == 'handshake') {
            return http.Response('{"js":{"token":"token-1"}}', 200);
          }
          return http.Response(
            '{"js":{"cmd":"http://media.test/play?stream=.&x=1"}}',
            200,
          );
        },
      );

      final resolved = await service.resolve(
        account: {'url': 'portal.test', 'macAddress': '00:11:22:33:44:55'},
        channel: {
          'channelId': 'episode-provider-id',
          'episodeNum': '42:0',
          'cmd': 'https://portal.test/series/original.mkv',
        },
        action: 'series',
        series: '42:0',
      );

      expect(captured.last.queryParameters['type'], 'vod');
      expect(captured.last.queryParameters['series'], '42:0');
      expect(resolved, contains('stream=42'));
    },
  );

  test('falls back to cached command when handshake cannot connect', () async {
    final service = DesktopStalkerPlayerService(
      send: (_, _, _, _) async => http.Response('', 503),
    );
    final resolved = await service.resolve(
      account: {'url': 'http://portal.test', 'macAddress': '00:11:22:33:44:55'},
      channel: {'channelId': '7', 'cmd': 'https://media.test/live/7.ts'},
      action: 'itv',
    );
    expect(resolved, 'https://media.test/live/7.ts');
  });

  test(
    'refreshes the Stalker token once after create_link returns no URL',
    () async {
      final actions = <String>[];
      final authorization = <String?>[];
      final service = DesktopStalkerPlayerService(
        timestampMilliseconds: () => 777,
        send: (uri, headers, method, body) async {
          final action = uri.queryParameters['action']!;
          actions.add(action);
          authorization.add(headers['Authorization']);
          if (action == 'handshake') {
            final token = actions.where((value) => value == 'handshake').length;
            return http.Response('{"js":{"token":"token-$token"}}', 200);
          }
          if (authorization.last == 'Bearer token-1') {
            return http.Response('{"js":{}}', 200);
          }
          return http.Response(
            '{"js":{"cmd":"https://media.test/live/7.ts?signature=fresh"}}',
            200,
          );
        },
      );

      final resolved = await service.resolve(
        account: {
          'url': 'https://portal.test/load.php',
          'serverPortalUrl': 'https://portal.test/load.php',
          'macAddress': '00:11:22:33:44:55',
        },
        channel: {'channelId': '7', 'cmd': 'https://portal.test/live?stream=7'},
        action: 'itv',
      );

      expect(actions, ['handshake', 'create_link', 'handshake', 'create_link']);
      expect(authorization, [null, 'Bearer token-1', null, 'Bearer token-2']);
      expect(resolved, contains('signature=fresh'));
      expect(resolved, contains('stream=7'));
    },
  );

  test(
    'discovers an unset portal endpoint and normalizes ffmpeg stream commands',
    () async {
      final requests = <(Uri, String, String?)>[];
      final service = DesktopStalkerPlayerService(
        send: (uri, headers, method, body) async {
          requests.add((uri, method, body));
          if (uri.path.endsWith('xpcom.common.js')) {
            return http.Response('', 404);
          }
          final isDiscoveredEndpoint =
              uri.path == '/stalker_portal/c/portal.php';
          final action =
              uri.queryParameters['action'] ??
              Uri.splitQueryString(body ?? '')['action'];
          if (action == 'handshake' && isDiscoveredEndpoint) {
            return http.Response('{"js":{"token":"discovered-token"}}', 200);
          }
          if (action == 'handshake') {
            return http.Response('{"js":{"token":"session-token"}}', 200);
          }
          if (action == 'create_link') {
            return http.Response(
              '{"js":{"cmd":"ffmpeg /live/play/7.ts?token=fresh"}}',
              200,
            );
          }
          return http.Response('', 404);
        },
      );

      final resolved = await service.resolve(
        account: {
          'id': '12',
          'type': 'STALKER_PORTAL',
          'url': 'http://portal.test/stalker_portal',
          'macAddress': '00:11:22:33:44:55',
        },
        channel: {'channelId': '7', 'cmd': 'ffmpeg /live/play/7.ts?stream=7'},
        action: 'itv',
      );

      expect(
        requests.any(
          (request) =>
              request.$1.path == '/stalker_portal/c/portal.php' &&
              request.$1.queryParameters['action'] == 'handshake',
        ),
        isTrue,
      );
      expect(
        resolved,
        'http://portal.test/live/play/7.ts?token=fresh&stream=7',
      );
    },
  );

  test(
    'create_link stays GET when the account handshake method is POST',
    () async {
      final methods = <(String, String)>[];
      final service = DesktopStalkerPlayerService(
        send: (uri, headers, method, body) async {
          final action =
              uri.queryParameters['action'] ??
              Uri.splitQueryString(body ?? '')['action'] ??
              '';
          methods.add((action, method));
          if (action == 'handshake') {
            return http.Response('{"js":{"token":"token-1"}}', 200);
          }
          return http.Response(
            '{"js":{"cmd":"http://media.test/live/7.ts"}}',
            200,
          );
        },
      );

      await service.resolve(
        account: {
          'serverPortalUrl': 'http://portal.test/portal.php',
          'httpMethod': 'POST',
          'macAddress': '00:11:22:33:44:55',
        },
        channel: {'channelId': '7', 'cmd': 'http://portal.test/live?stream=7'},
        action: 'itv',
      );

      expect(methods, [('handshake', 'POST'), ('create_link', 'GET')]);
    },
  );
}
