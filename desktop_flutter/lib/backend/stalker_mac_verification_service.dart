import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'handshake_profile.dart';
import 'ping_stalker_portal.dart';

typedef StalkerMacVerificationTransport = Future<StalkerPingResponse> Function(
  String url,
  Map<String, String> headers,
  String method,
  String? body,
);

class StalkerMacVerificationResult {
  const StalkerMacVerificationResult({
    required this.valid,
    required this.expiryDate,
    required this.status,
  });

  final bool valid;
  final String expiryDate;
  final String status;
}

/// Production Stalker MAC verification over the account's portal protocol.
class StalkerMacVerificationService {
  StalkerMacVerificationService({
    StalkerMacVerificationTransport? send,
    this._ping = const PingStalkerPortal(),
    this._profiles = const HandshakeProfileReader(),
  }) : _send = send ?? _sendHttp;

  static const _userAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 '
      '(KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';
  static const _maxResponseBytes = 2 * 1024 * 1024;

  final StalkerMacVerificationTransport _send;
  final PingStalkerPortal _ping;
  final HandshakeProfileReader _profiles;

  Future<StalkerMacVerificationResult> verify(
    Map<String, Object?> account,
    String candidateMac,
  ) async {
    final url = _string(account['url']);
    final timezone = _value(account['timezone'], 'Europe/London');
    final httpMethod = _value(account['httpMethod'], 'GET').toUpperCase();
    final portalUrl = _string(account['serverPortalUrl']).trim().isNotEmpty
        ? _string(account['serverPortalUrl']).trim()
        : await _ping.ping(
            StalkerPingAccount(
              url: url,
              macAddress: candidateMac,
              timezone: timezone,
              httpMethod: httpMethod,
            ),
            sendRequest: (target, headers, method) async =>
                _send(target, headers, method, null),
          );
    if (portalUrl.trim().isEmpty) return _invalid;

    final serial = _value(account['serialNumber'], _randomHex(64));
    final deviceId1 = _value(account['deviceId1'], _randomHex(64));
    final deviceId2 = _value(account['deviceId2'], deviceId1);
    final baseHeaders = _headers(
      portalUrl: portalUrl,
      mac: candidateMac,
      timezone: timezone,
      token: '',
      method: httpMethod,
    );
    final handshake = await _request(
      portalUrl,
      {
        'type': 'stb',
        'action': 'handshake',
        'token': '',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      },
      baseHeaders,
      httpMethod,
    );
    final token = _profiles.parseJasonToken(handshake);
    if (token.isEmpty) return _invalid;

    final profileHeaders = _headers(
      portalUrl: portalUrl,
      mac: candidateMac,
      timezone: timezone,
      token: token,
      method: httpMethod,
    );
    final profileJson = await _request(
      portalUrl,
      {
        'type': 'stb',
        'action': 'get_profile',
        'hd': '1',
        'ver':
            'ImageDescription: 0.2.18-r23-250; ImageDate: Wed Aug 29 '
            '10:49:53 EEST 2018; PORTAL version: 5.6.9; API Version: JS API '
            'version: 343; STB API version: 146; Player Engine version: 0x58c',
        'num_banks': '2',
        'sn': serial,
        'stb_type': 'MAG250',
        'client_type': 'STB',
        'image_version': '218',
        'video_out': 'hdmi',
        'device_id': deviceId1,
        'device_id2': deviceId2,
        'signature': _value(account['signature'], _randomHex(64)),
        'auth_second_step': '1',
        'hw_version': '1.7-BD-00',
        'not_valid_token': '0',
        'metrics': jsonEncode({
          'mac': candidateMac,
          'sn': serial,
          'type': 'STB',
          'model': 'MAG250',
          'uid': '',
          'random': _randomHex(39),
        }),
        'hw_version_2': _randomHex(39),
        'api_signature': '262',
        'prehash': '',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      },
      profileHeaders,
      httpMethod,
    );
    final info = HandshakeAccountInfo();
    _profiles.applyProfileDetails(info, profileJson);
    final accountInfoJson = await _request(
      portalUrl,
      {
        'type': 'account_info',
        'action': 'get_main_info',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      },
      profileHeaders,
      httpMethod,
    );
    _profiles.applyAccountInfoDetails(info, accountInfoJson);

    final categories = await _request(
      portalUrl,
      {
        'type': 'itv',
        'action': 'get_genres',
        'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
      },
      profileHeaders,
      httpMethod,
    );
    final valid = _hasCategories(categories);
    final status = switch (info.accountStatus) {
      HandshakeAccountStatus.active => 'active',
      HandshakeAccountStatus.suspended => 'suspended',
      null => 'unknown',
    };
    return StalkerMacVerificationResult(
      valid: valid,
      expiryDate: _string(info.expireDate),
      status: status,
    );
  }

  Future<String> _request(
    String baseUrl,
    Map<String, String> params,
    Map<String, String> headers,
    String method,
  ) async {
    final uri = Uri.parse(baseUrl);
    final body = _form(params);
    final target = method == 'POST'
        ? uri
        : uri.replace(queryParameters: {...uri.queryParameters, ...params});
    final StalkerPingResponse result;
    try {
      result = await _send(
        target.toString(),
        headers,
        method,
        method == 'POST' ? body : null,
      );
    } on SocketException {
      return '';
    } on TimeoutException {
      return '';
    } on HttpException {
      return '';
    }
    if (result.statusCode < 200 || result.statusCode >= 300) return '';
    return result.body;
  }

  Map<String, String> _headers({
    required String portalUrl,
    required String mac,
    required String timezone,
    required String token,
    required String method,
  }) => {
    'User-Agent': _userAgent,
    'X-User-Agent': 'Model: MAG250; Link: WiFi',
    'Referer': portalUrl,
    'Accept': '*/*',
    'Pragma': 'no-cache',
    'Cookie': 'mac=$mac; stb_lang=en; timezone=$timezone;',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    if (method == 'POST') 'Content-Type': 'application/x-www-form-urlencoded',
  };

  String _form(Map<String, String> values) => values.entries
      .map(
        (entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
      )
      .join('&');

  bool _hasCategories(String source) {
    if (source.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return false;
      final js = decoded['js'];
      if (js is List) return js.isNotEmpty;
      if (js is Map) {
        final data = js['data'];
        if (data is List) return data.isNotEmpty;
        if (data is Map) return data.isNotEmpty;
      }
      return false;
    } on FormatException {
      return false;
    }
  }

  String _randomHex(int length) {
    final random = Random.secure();
    return List<String>.generate(
      length,
      (_) => random.nextInt(16).toRadixString(16),
    ).join().toUpperCase();
  }

  String _string(Object? value) => value?.toString() ?? '';
  String _value(Object? value, String fallback) =>
      _string(value).trim().isEmpty ? fallback : _string(value).trim();

  static const _invalid = StalkerMacVerificationResult(
    valid: false,
    expiryDate: '',
    status: 'unknown',
  );

  static Future<StalkerPingResponse> _sendHttp(
    String url,
    Map<String, String> headers,
    String method,
    String? body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.openUrl(method, Uri.parse(url));
      headers.forEach(request.headers.set);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (builder.length + chunk.length > _maxResponseBytes) {
          throw const HttpException('Stalker response exceeds the size limit');
        }
        builder.add(chunk);
      }
      return StalkerPingResponse(
        statusCode: response.statusCode,
        body: utf8.decode(builder.takeBytes(), allowMalformed: true),
      );
    } finally {
      client.close(force: true);
    }
  }
}
