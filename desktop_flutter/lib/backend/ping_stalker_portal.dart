import 'dart:async';
import 'dart:convert';
import 'dart:io';

class StalkerPingAccount {
  const StalkerPingAccount({
    required this.url,
    required this.macAddress,
    required this.timezone,
    required this.httpMethod,
  });

  final String url;
  final String macAddress;
  final String timezone;
  final String httpMethod;
}

class StalkerPingResponse {
  const StalkerPingResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

typedef StalkerPingTransport = Future<StalkerPingResponse> Function(
  String url,
  Map<String, String> headers,
  String method,
);

/// Discovers the Stalker portal API endpoint without requiring a live provider.
class PingStalkerPortal {
  const PingStalkerPortal();

  Future<String> ping(
    StalkerPingAccount account, {
    required StalkerPingTransport sendRequest,
  }) async {
    final baseUrl = ensureAbsoluteUrl(account.url);
    final defaultEndpoint = getDefaultApiEndpoint(account.url);
    final scriptUrl = '${baseUrl}xpcom.common.js';
    final method = account.httpMethod.trim().isEmpty
        ? 'GET'
        : account.httpMethod.trim().toUpperCase();

    try {
      final response = await sendRequest(
        scriptUrl,
        const {
          'User-Agent':
              'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3',
        },
        method,
      );
      if (response.statusCode == 200) {
        final discovered = parsePortalApiServer(response.body, baseUrl);
        if (discovered.isNotEmpty &&
            discovered.toLowerCase() != defaultEndpoint.toLowerCase()) {
          return discovered;
        }
      }
    } catch (error) {
      if (isNetworkFailure(error)) return defaultEndpoint;
    }

    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    for (final path in const [
      '/c/portal.php',
      '/stalker_portal/c/portal.php',
      '/portal.php',
      '/server/load.php',
      '/stalker_portal/server/load.php',
      '/server/portal.php',
      '/mag/c/portal.php',
    ]) {
      final target = '$cleanBase$path';
      final handshakeUrl =
          '$target?type=stb&action=handshake&JsHttpRequest=${DateTime.now().millisecondsSinceEpoch}-xml';
      try {
        final response = await sendRequest(
          handshakeUrl,
          {
            'User-Agent':
                'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3',
            'X-User-Agent': 'Model: MAG250; Link: WiFi',
            'Referer': target,
            'Cookie':
                'mac=${account.macAddress}; stb_lang=en; timezone=${account.timezone}',
          },
          method,
        );
        if (response.statusCode == 200 && hasHandshakeToken(response.body)) {
          return target;
        }
      } catch (error) {
        if (isNetworkFailure(error)) break;
      }
    }
    return defaultEndpoint;
  }

  String parsePortalApiServer(String? script, String? baseUrl) {
    final source = script ?? '';
    final base = baseUrl ?? '';
    final serverUrl = prepareServerUrl(source, base);
    if (serverUrl.trim().isNotEmpty && isValidUrl(serverUrl)) return serverUrl;

    final lowered = source.toLowerCase();
    for (final keyword in const ['portal.php', 'load.php']) {
      final index = lowered.indexOf(keyword);
      if (index < 0) continue;
      var slash = lowered.lastIndexOf('/', index);
      for (final quote in const ["'", '"']) {
        final quoteIndex = lowered.lastIndexOf(quote, index);
        if (quoteIndex >= 0 &&
            quoteIndex + 1 < source.length &&
            source[quoteIndex + 1] == '/') {
          slash = quoteIndex + 1;
          break;
        }
      }
      if (slash < 0) continue;
      final path = source.substring(slash, index + keyword.length);
      final resolved = combineUrlWithPath(base, path);
      if (isValidUrl(resolved)) return resolved;
    }
    return getDefaultApiEndpoint(base);
  }

  bool hasHandshakeToken(String? response) {
    if (response == null || response.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(response);
      if (decoded is! Map) return false;
      final js = decoded['js'];
      return _nonBlank(js is Map ? js['token'] : null) ||
          _nonBlank(decoded['token']);
    } on FormatException {
      return false;
    }
  }

  String ensureAbsoluteUrl(String? value) {
    if (value == null || value.trim().isEmpty) return 'http://';
    if (value.contains('://')) {
      return value.endsWith('/') ? value : '$value/';
    }
    return 'http://$value';
  }

  String combineUrlWithPath(String baseUrl, String path) {
    if (path.trim().isEmpty) return baseUrl;
    final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    final relativePath = path.startsWith('/') ? path.substring(1) : path;
    return '$base$relativePath';
  }

  bool isValidUrl(String? value) {
    if (value == null || value.trim().isEmpty) return false;
    return Uri.tryParse(value) != null && value.contains('://');
  }

  String getDefaultApiEndpoint(String? baseUrl) {
    final base = ensureAbsoluteUrl(baseUrl);
    final lowered = base.toLowerCase();
    if (lowered.contains('/c/') &&
        !lowered.endsWith('.php/') &&
        !lowered.endsWith('.php')) {
      final cIndex = lowered.indexOf('/c/');
      return '${base.substring(0, cIndex + 1)}server/load.php';
    }
    // Preserve the Java fallback's behavior for a base URL without a trailing slash.
    return '${base}portal.php';
  }

  String? extractActiveAssignment(String? script, String assignment) =>
      _extractActiveAssignment(script ?? '', assignment);

  bool isNetworkFailure(Object? error) {
    var current = error;
    final seen = <Object>{};
    while (current != null && seen.add(current)) {
      if (current is SocketException || current is TimeoutException) {
        return true;
      }
      final type = current.runtimeType.toString();
      if (type.contains('ConnectTimeoutException') ||
          type.contains('ConnectionRequestTimeoutException') ||
          type.contains('UnknownHost')) {
        return true;
      }
      current = _causeOf(current);
    }
    return false;
  }

  String rootCauseMessage(Object? error) {
    var current = error;
    final seen = <Object>{};
    while (current != null && seen.add(current)) {
      final cause = _causeOf(current);
      if (cause == null) break;
      current = cause;
    }
    if (current == null) return '';
    final type = current.runtimeType.toString();
    final name = type.contains('UnknownHost')
        ? 'UnknownHostException'
        : type.replaceFirst(RegExp(r'^_'), '');
    final message = _messageOf(current);
    return message.isEmpty ? name : '$name: $message';
  }

  String prepareServerUrl(String script, String baseUrl) {
    final assignment = extractActiveAssignment(script, 'this.ajax_loader=');
    if (assignment == null || assignment.trim().isEmpty) return '';
    var path = assignment
        .replaceAll("'", '')
        .replaceAll('"', '')
        .replaceAll('+', '')
        .replaceAll(' ', '')
        .replaceAll(';', '');
    final pattern = _extractPattern(script);
    final protocol = extractPortalParam(
      script,
      'this.portal_protocol=',
      'document.URL.replace(pattern,',
    );
    final ip = extractPortalParam(
      script,
      'this.portal_ip=',
      'document.URL.replace(pattern,',
    );
    final port = extractPortalParam(
      script,
      'this.portal_port=',
      'document.URL.replace(pattern,',
    );
    final portalPath = extractPortalParam(
      script,
      'this.portal_path=',
      'document.URL.replace(pattern,',
    );
    if (pattern.isNotEmpty) {
      if (protocol != null) path = path.replaceAll('this.portal_protocol', protocol);
      if (ip != null) path = path.replaceAll('this.portal_ip', ip);
      if (port != null) path = path.replaceAll('this.portal_port', port);
      if (portalPath != null) path = path.replaceAll('this.portal_path', portalPath);
    }
    return ensureAbsoluteServerUrl(path, baseUrl);
  }

  String ensureAbsoluteServerUrl(String path, String baseUrl) {
    if (path.trim().isEmpty || path.contains('://')) return path;
    final base = ensureAbsoluteUrl(baseUrl);
    return path.startsWith('/')
        ? '$base${path.substring(1)}'
        : '$base$path';
  }

  String? _extractActiveAssignment(String script, String assignment) {
    const functionMarker = 'this.get_server_params=function()';
    final functionStart = script.indexOf(functionMarker);
    if (functionStart < 0) return '';
    var offset = functionStart + functionMarker.length;
    while (offset < script.length) {
      final index = script.indexOf(assignment, offset);
      if (index < 0) return '';
      final prefix = script.substring(offset, index).trimRight();
      if (prefix.endsWith('//') || prefix.endsWith('/*') || prefix.endsWith('*')) {
        offset = index + assignment.length;
        continue;
      }
      final end = script.indexOf(';', index + assignment.length);
      return end < 0 ? '' : script.substring(index + assignment.length, end);
    }
    return '';
  }

  String? extractPortalParam(
    String? script,
    String assignment,
    String terminator,
  ) {
    final value = extractActiveAssignment(script, assignment);
    if (value == null || value.trim().isEmpty) return null;
    return value
        .replaceAll(terminator, '')
        .replaceAll('"', '')
        .replaceAll(')', '');
  }

  String _extractPattern(String script) {
    final functionStart = script.indexOf('this.get_server_params=function()');
    if (functionStart < 0) return '';
    final tail = script.substring(functionStart);
    final match = RegExp(
      r"""var\s+pattern\s*=\s*(["'])(.*?)\1;""",
    ).firstMatch(tail);
    return match?.group(2) ?? '';
  }

  Object? _causeOf(Object error) {
    try {
      return (error as dynamic).cause as Object?;
    } catch (_) {
      return null;
    }
  }

  String _messageOf(Object error) {
    try {
      return ((error as dynamic).message as Object?)?.toString() ?? '';
    } catch (_) {
      final value = error.toString();
      return value == 'Instance of \'${error.runtimeType}\'' ? '' : value;
    }
  }

  bool _nonBlank(Object? value) =>
      value != null && value.toString().trim().isNotEmpty;
}
