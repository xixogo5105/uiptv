import 'dart:convert';
import 'dart:io';

typedef DesktopApiAccessDecision = ({
  bool allowed,
  int? statusCode,
  String? error,
});

class DesktopApiSecurityFilter {
  const DesktopApiSecurityFilter(this.expectedToken);

  final String? expectedToken;

  DesktopApiAccessDecision authorize({
    required String requestUri,
    required String? remoteAddress,
    required String? authorization,
  }) {
    final path = Uri.tryParse(requestUri)?.path ?? requestUri;
    if (!path.startsWith('/api/v1/')) {
      return (allowed: true, statusCode: null, error: null);
    }
    if (!_isLoopbackAddress(remoteAddress)) {
      return (
        allowed: false,
        statusCode: 403,
        error: 'Desktop API is loopback-only',
      );
    }

    const prefix = 'Bearer ';
    if (authorization == null ||
        authorization.length < prefix.length ||
        authorization.substring(0, prefix.length).toLowerCase() !=
            prefix.toLowerCase() ||
        !_constantTimeEquals(
          expectedToken,
          authorization.substring(prefix.length).trim(),
        )) {
      return (
        allowed: false,
        statusCode: 401,
        error: 'Missing or invalid desktop API token',
      );
    }
    return (allowed: true, statusCode: null, error: null);
  }
}

class LocalRequestOriginFilter {
  const LocalRequestOriginFilter({
    this.serverBindAddresses = const ['127.0.0.1'],
  });

  final List<String> serverBindAddresses;

  DesktopApiAccessDecision authorize({
    required String? scheme,
    required String? host,
    required int serverPort,
    required String? origin,
    String? fetchSite,
  }) {
    final hostAuthority = _parseAuthority(
      scheme == null || host == null ? null : '$scheme://$host',
    );
    if (hostAuthority == null ||
        hostAuthority.port != serverPort ||
        !_isLocalHost(hostAuthority.host)) {
      return (allowed: false, statusCode: 403, error: 'Forbidden');
    }

    if (origin != null) {
      final originAuthority = _parseAuthority(origin);
      if (originAuthority == null || originAuthority != hostAuthority) {
        return (allowed: false, statusCode: 403, error: 'Forbidden');
      }
    }
    if (fetchSite?.toLowerCase() == 'cross-site') {
      return (allowed: false, statusCode: 403, error: 'Forbidden');
    }
    return (allowed: true, statusCode: null, error: null);
  }

  bool _isLocalHost(String host) {
    const loopbackHosts = {'localhost', '127.0.0.1', '::1'};
    if (loopbackHosts.contains(_normalizeHost(host))) return true;
    final normalized = _normalizeHost(host);
    return serverBindAddresses.any(
      (address) => _normalizeHost(address) == normalized,
    );
  }
}

({String scheme, String host, int port})? _parseAuthority(String? value) {
  if (value == null || value.trim().isEmpty || value.toLowerCase() == 'null') {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasScheme ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port < 0) ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final scheme = uri.scheme.toLowerCase();
  final port = uri.hasPort
      ? uri.port
      : scheme == 'https'
      ? 443
      : 80;
  return (scheme: scheme, host: _normalizeHost(uri.host), port: port);
}

String _normalizeHost(String value) {
  var host = value.trim().toLowerCase();
  if (host.startsWith('[') && host.endsWith(']')) {
    host = host.substring(1, host.length - 1);
  }
  return host;
}

bool _isLoopbackAddress(String? remoteAddress) {
  if (remoteAddress == null || remoteAddress.trim().isEmpty) return false;
  var address = remoteAddress.trim().toLowerCase();
  if (address.startsWith('[')) {
    final close = address.indexOf(']');
    if (close >= 0) address = address.substring(1, close);
  }
  if (address == 'localhost') return true;
  if (address == '0:0:0:0:0:0:0:1') return true;
  return InternetAddress.tryParse(address)?.isLoopback ?? false;
}

bool _constantTimeEquals(String? expected, String supplied) {
  if (expected == null) return false;
  final expectedBytes = utf8.encode(expected);
  final suppliedBytes = utf8.encode(supplied);
  var difference = expectedBytes.length ^ suppliedBytes.length;
  final count = expectedBytes.length > suppliedBytes.length
      ? expectedBytes.length
      : suppliedBytes.length;
  for (var index = 0; index < count; index++) {
    final left = index < expectedBytes.length ? expectedBytes[index] : 0;
    final right = index < suppliedBytes.length ? suppliedBytes[index] : 0;
    difference |= left ^ right;
  }
  return difference == 0;
}
