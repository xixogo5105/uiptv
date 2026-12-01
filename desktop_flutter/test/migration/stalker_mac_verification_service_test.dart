import 'package:desktop_flutter/backend/stalker_mac_verification_service.dart';
import 'package:desktop_flutter/backend/ping_stalker_portal.dart';
import 'package:test/test.dart';

void main() {
  test('verifies candidate MAC through handshake and category request', () async {
    final calls =
        <({String url, Map<String, String> headers, String method})>[];
    final service = StalkerMacVerificationService(
      send: (url, headers, method, body) async {
        calls.add((url: url, headers: headers, method: method));
        final uri = Uri.parse(url);
        if (uri.path.endsWith('xpcom.common.js')) {
          return const StalkerPingResponse(statusCode: 404, body: '');
        }
        switch (uri.queryParameters['action']) {
          case 'handshake':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"token":"candidate-token"}}',
            );
          case 'get_profile':
            return const StalkerPingResponse(
              statusCode: 200,
              body:
                  '{"js":{"tariff_expired_date":"2027-05-01","blocked":false}}',
            );
          case 'get_main_info':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"account_info":"active"}}',
            );
          case 'get_genres':
            return const StalkerPingResponse(
              statusCode: 200,
              body: '{"js":{"data":[{"id":"1","title":"News"}]}}',
            );
          default:
            return const StalkerPingResponse(statusCode: 404, body: '');
        }
      },
    );

    final result = await service.verify({
      'url': 'http://portal.test/',
      'macAddress': '00:11:22:33:44:55',
      'macAddressList': '00:11:22:33:44:55',
      'timezone': 'Europe/London',
      'httpMethod': 'GET',
    }, 'AA:BB:CC:DD:EE:FF');

    expect(result.valid, isTrue);
    expect(result.expiryDate, '2027-05-01');
    expect(result.status, 'active');
    expect(calls, hasLength(6));
    expect(calls.last.headers['Cookie'], contains('mac=AA:BB:CC:DD:EE:FF'));
    expect(calls.last.headers['Authorization'], 'Bearer candidate-token');
    expect(calls.last.url, contains('action=get_genres'));
    expect(calls.first.url, contains('xpcom.common.js'));
  });

  test('returns invalid when the portal gives no usable categories', () async {
    final service = StalkerMacVerificationService(
      send: (url, headers, method, body) async {
        final uri = Uri.parse(url);
        if (uri.queryParameters['action'] == 'handshake') {
          return const StalkerPingResponse(
            statusCode: 200,
            body: '{"js":{"token":"token"}}',
          );
        }
        if (uri.queryParameters['action'] == 'get_genres') {
          return const StalkerPingResponse(
            statusCode: 200,
            body: '{"js":{"data":[]}}',
          );
        }
        return const StalkerPingResponse(statusCode: 200, body: '{"js":{}}');
      },
    );

    final result = await service.verify({
      'url': 'http://portal.test/',
      'serverPortalUrl': 'http://portal.test/portal.php',
      'httpMethod': 'GET',
    }, 'AA:BB:CC:DD:EE:FF');
    expect(result.valid, isFalse);
    expect(result.status, 'active');
  });
}
