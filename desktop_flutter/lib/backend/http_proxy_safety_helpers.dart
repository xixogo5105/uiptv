import 'dart:io';
import 'dart:convert';

class HttpProxySafetyHelpers {
  const HttpProxySafetyHelpers();

  ProxyCookieJar createCookieJar() => ProxyCookieJar();

  void collectCookies(
    Map<String, List<String>?>? responseHeaders,
    ProxyCookieJar? cookies,
  ) {
    if (responseHeaders == null || cookies == null) return;
    for (final entry in responseHeaders.entries) {
      if (entry.key.toLowerCase() != 'set-cookie') continue;
      for (final value in entry.value ?? const []) {
        if (value.trim().isEmpty) continue;
        final pair = value.split(';').first.trim();
        final separator = pair.indexOf('=');
        if (separator <= 0) continue;
        final key = pair.substring(0, separator).trim();
        if (key.isEmpty) continue;
        cookies.values.removeWhere((existing) => existing.startsWith('$key='));
        cookies.values.add(pair);
      }
    }
  }

  String firstHeader(Map<String, List<String>?>? headers, String? name) {
    if (headers == null || name == null || name.trim().isEmpty) return '';
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() != name.toLowerCase()) continue;
      final values = entry.value;
      if (values == null || values.isEmpty || values.first.trim().isEmpty) {
        return '';
      }
      return values.first;
    }
    return '';
  }

  Map<String, String> buildUpstreamHeaders({
    required String currentUrl,
    required ProxyCookieJar cookies,
    required Map<String, String?> forwardedHeaders,
  }) {
    final stalkerStyle = isPortalPlaybackPath(currentUrl) &&
        (currentUrl.toLowerCase().contains('mac=') ||
            currentUrl.toLowerCase().contains('play_token='));
    final headers = <String, String>{
      'User-Agent': stalkerStyle
          ? 'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3'
          : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36',
      'Accept': _nonBlank(forwardedHeaders['Accept'])
          ? forwardedHeaders['Accept']!
          : '*/*',
      'Accept-Encoding': 'identity',
    };
    final portalStyle = isPortalPlaybackPath(currentUrl);
    final forcePortalHeaders =
        portalStyle || hasNumericLastPathSegment(currentUrl);
    if (currentUrl.toLowerCase().contains('.m3u8')) {
      headers['Cache-Control'] = 'no-cache';
      headers['Pragma'] = 'no-cache';
    }
    if (portalStyle &&
        (currentUrl.contains('mac=') || currentUrl.contains('play_token='))) {
      headers['X-User-Agent'] = 'Model: MAG250; Link: WiFi';
      headers['Pragma'] = 'no-store';
    }
    final range = forwardedHeaders['Range'];
    if (_nonBlank(range)) headers['Range'] = range!;
    final origin = _resolveForwardedHeader(
      currentUrl,
      forwardedHeaders['Origin'],
      forcePortalHeaders: forcePortalHeaders,
      referer: false,
    );
    final referer = _resolveForwardedHeader(
      currentUrl,
      forwardedHeaders['Referer'],
      forcePortalHeaders: forcePortalHeaders,
      referer: true,
    );
    if (origin.isNotEmpty) headers['Origin'] = origin;
    if (referer.isNotEmpty) headers['Referer'] = referer;

    if (portalStyle) {
      final mac = queryParam(currentUrl, 'mac');
      if (mac.isNotEmpty) {
        if (!cookies.values.any((value) => value.startsWith('mac='))) {
          cookies.values.add('mac=$mac');
        }
        headers['Cookie'] = 'mac=$mac; stb_lang=en; timezone=Europe/London;';
      }
    }
    if (cookies.values.isNotEmpty) {
      headers.putIfAbsent('Cookie', () => cookies.values.join('; '));
    }
    return headers;
  }

  String originOf(String? value) {
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) return '';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${_hostOf(uri)}$port';
  }

  bool sameOrigin(String? first, String? second) {
    final firstOrigin = originOf(first);
    return firstOrigin.isNotEmpty && firstOrigin == originOf(second);
  }

  bool isLocalOrigin(String? value, {String publishedHost = '127.0.0.1'}) {
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return false;
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || host == '::1' || host == '[::1]') return true;
    if (host == publishedHost.toLowerCase()) return true;
    final address = InternetAddress.tryParse(host);
    return address != null && address.isLoopback;
  }

  bool isAllowedTargetUrl(String? value) {
    if (value == null || value.trim().isEmpty) return false;
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        (uri.hasPort && (uri.port == 0 || uri.port > 65535))) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || host.endsWith('.localhost') || host.endsWith('.local')) {
      return false;
    }
    final address = InternetAddress.tryParse(host);
    return address == null || !isBlockedAddress(address);
  }

  String hostOf(Uri? uri) {
    if (uri == null || uri.host.isEmpty) return '';
    return _hostOf(uri);
  }

  bool isBlockedAddress(InternetAddress? address) {
    if (address == null) return true;
    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      final a = bytes[0];
      final b = bytes[1];
      if (a == 0 || a == 10 || a == 127 || a >= 224) return true;
      if (a == 100 && b >= 64 && b <= 127) return true;
      if (a == 169 && b == 254) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 192 &&
          ((b == 0) ||
              (b == 88 && bytes[2] == 99) ||
              b == 168)) {
        return true;
      }
      if (a == 198 &&
          ((b == 18 || b == 19) || (b == 51 && bytes[2] == 100))) {
        return true;
      }
      if (a == 203 && b == 0 && bytes[2] == 113) return true;
      return false;
    }

    if (bytes.length == 16) {
      final ipv4Mapped = bytes
          .take(10)
          .every((value) => value == 0) &&
          bytes[10] == 0xff &&
          bytes[11] == 0xff;
      if (ipv4Mapped) {
        return isBlockedAddress(InternetAddress.fromRawAddress(bytes.sublist(12)));
      }
      if (bytes.every((value) => value == 0)) return true;
      if (bytes.take(15).every((value) => value == 0) && bytes[15] == 1) {
        return true;
      }
      if ((bytes[0] & 0xfe) == 0xfc) return true;
      if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true;
      if (bytes[0] == 0xff) return true;
      if (bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          bytes[2] == 0x0d &&
          bytes[3] == 0xb8) {
        return true;
      }
    }
    return false;
  }

  String queryParam(String? value, String key) {
    if (value == null) return '';
    return Uri.tryParse(value)?.queryParameters[key] ?? '';
  }

  int resolveContentLength(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    return parsed == null || parsed < 0 ? 0 : parsed;
  }

  bool isPortalPlaybackPath(String? value) {
    if (value == null || value.trim().isEmpty) return false;
    final uri = Uri.tryParse(value.trim());
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    if (path.endsWith('/live.php') || path.endsWith('/movie.php')) return true;
    return RegExp(r'/live/play/[^/]+/?$').hasMatch(path);
  }

  String build406Fallback(String? value) {
    if (value == null) return '';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.path.isEmpty) return value;
    if (uri.path.toLowerCase().endsWith('.ts')) return value;
    final segment = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    if (!isAsciiDigits(segment)) return value;
    final replacementPath = '${uri.path}.ts';
    return uri.replace(path: replacementPath).toString();
  }

  String extensionOf(String? value) {
    if (value == null) return '';
    final path = Uri.tryParse(value)?.path ?? value;
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool hasNumericLastPathSegment(String? value) {
    if (value == null) return false;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.pathSegments.isEmpty) return false;
    final segment = uri.pathSegments.last;
    final dot = segment.lastIndexOf('.');
    return isAsciiDigits(dot < 0 ? segment : segment.substring(0, dot));
  }

  bool isAsciiDigits(String? value) =>
      value != null && value.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(value);

  bool isNumericHost(String? host) {
    if (host == null || host.trim().isEmpty) return false;
    final value = host.trim();
    if (value.contains(':')) return true;
    final octets = value.split('.');
    if (octets.length != 4) return false;
    return octets.every((octet) {
      if (!isAsciiDigits(octet)) return false;
      final parsed = int.tryParse(octet);
      return parsed != null && parsed <= 255;
    });
  }

  bool isValidIpv4Literal(String? value) {
    if (value == null) return false;
    final octets = value.split('.');
    return octets.length == 4 && octets.every(isValidIpv4Octet);
  }

  bool isValidIpv4Octet(String? octet) {
    if (!isAsciiDigits(octet)) return false;
    final parsed = int.tryParse(octet!);
    return parsed != null && parsed <= 255;
  }

  String redirectHostHeader(String? originalAuthority, String? currentUrl) {
    if (originalAuthority == null ||
        originalAuthority.trim().isEmpty ||
        currentUrl == null ||
        currentUrl.trim().isEmpty) {
      return '';
    }
    final uri = Uri.tryParse(currentUrl.trim());
    if (uri == null || !isNumericHost(uri.host)) return '';
    return originalAuthority;
  }

  String? resolveRedirect(
    String? currentUrl,
    String? location, {
    bool Function(String url)? targetUrlValidator,
  }) {
    if (currentUrl == null ||
        location == null ||
        currentUrl.trim().isEmpty ||
        location.trim().isEmpty) {
      return null;
    }
    final current = Uri.tryParse(currentUrl.trim());
    if (current == null) return null;
    final resolved = current.resolve(location.trim());
    if (current.scheme.toLowerCase() == 'https' &&
        resolved.scheme.toLowerCase() == 'http') {
      return null;
    }
    final target = resolved.toString();
    final isAllowed = targetUrlValidator?.call(target) ?? isAllowedTargetUrl(target);
    return isAllowed ? target : null;
  }

  String authorityOf(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return Uri.tryParse(value.trim())?.authority ?? '';
  }

  String retryUrl({
    required String currentUrl,
    required int statusCode,
    String? location,
  }) {
    if (statusCode >= 300 && statusCode <= 399) {
      return resolveRedirect(currentUrl, location) ?? '';
    }
    if (statusCode == 406) {
      final fallback = build406Fallback(currentUrl);
      if (fallback.isNotEmpty &&
          fallback != currentUrl &&
          isAllowedTargetUrl(fallback)) {
        return fallback;
      }
    }
    return '';
  }

  bool shouldRewriteHlsPlaylist({
    required int? statusCode,
    required String? contentType,
    required String? requestUrl,
  }) {
    if (statusCode == null || statusCode < 200 || statusCode >= 300) {
      return false;
    }
    final type = contentType?.toLowerCase() ?? '';
    if (type.contains('mpegurl') || type.contains('application/vnd.apple')) {
      return true;
    }
    final uri = requestUrl == null ? null : Uri.tryParse(requestUrl);
    final path = uri?.path.toLowerCase() ?? '';
    return path.endsWith('.m3u8') || path.endsWith('.m3u');
  }

  String? rewriteHlsPlaylist(String? body, String? playlistUrl) {
    if (body == null ||
        body.isEmpty ||
        playlistUrl == null ||
        playlistUrl.trim().isEmpty ||
        !body.trim().startsWith('#EXTM3U')) {
      return body;
    }
    final lines = body.split(RegExp(r'\r?\n'));
    if (lines.length > 100000) return body;
    return lines.map((line) {
      final trimmed = line.trim();
      if (trimmed.startsWith('#')) {
        return rewriteHlsUriAttributes(line, playlistUrl);
      }
      if (trimmed.isEmpty) return line;
      return buildProxiedHlsUri(trimmed, playlistUrl);
    }).join('\n');
  }

  String rewriteHlsUriAttributes(String line, String playlistUrl) =>
      line.replaceAllMapped(RegExp(r'URI="([^"]*)"'), (match) {
        final uri = match.group(1)!;
        return 'URI="${buildProxiedHlsUri(uri, playlistUrl)}"';
      });

  String buildProxiedHlsUri(String candidate, String playlistUrl) {
    final trimmed = candidate.trim();
    if (trimmed.isEmpty) return candidate;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('data:') ||
        lower.startsWith('blob:') ||
        lower.startsWith('file:') ||
        trimmed.contains('/proxy-stream?src=') ||
        RegExp(r'\s').hasMatch(trimmed)) {
      return candidate;
    }
    try {
      final resolved = Uri.parse(playlistUrl).resolve(trimmed);
      if (!const {'http', 'https'}.contains(resolved.scheme.toLowerCase()) ||
          resolved.host.isEmpty) {
        return candidate;
      }
      final absolute = resolved.toString();
      if (absolute.isEmpty) return candidate;
      return '/proxy-stream?src=${Uri.encodeQueryComponent(absolute, encoding: utf8)}';
    } on FormatException {
      return candidate;
    }
  }

  String _hostOf(Uri uri) {
    final host = uri.host;
    return host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
  }

  String _resolveForwardedHeader(
    String currentUrl,
    String? forwarded,
    {required bool forcePortalHeaders, required bool referer}
  ) {
    final sourceOrigin = originOf(currentUrl);
    if (sourceOrigin.isEmpty) return '';
    if (!_nonBlank(forwarded) ||
        isLocalOrigin(forwarded) ||
        !sameOrigin(sourceOrigin, forwarded)) {
      if (!forcePortalHeaders) return '';
      return referer ? '$sourceOrigin/' : sourceOrigin;
    }
    return forwarded!;
  }

  bool _nonBlank(String? value) => value != null && value.trim().isNotEmpty;
}

class ProxyCookieJar {
  String? _authority;
  final List<String> values = [];

  void scopeTo(String nextAuthority) {
    if (_authority == null) {
      _authority = nextAuthority;
    } else if (_authority!.toLowerCase() != nextAuthority.toLowerCase()) {
      values.clear();
      _authority = nextAuthority;
    }
  }
}
