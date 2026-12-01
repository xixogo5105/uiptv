import 'dart:io';

typedef LocalRequestOriginInput = ({
  String scheme,
  String? hostHeader,
  String? originHeader,
  String? fetchSite,
  int serverPort,
  Set<String> allowedHosts,
});

typedef LocalRequestOriginDecision = ({bool allowed, int? statusCode});

/// Rejects DNS-rebinding Host headers and browser requests initiated by a
/// different origin, matching Java's LocalRequestOriginFilter contract.
class LocalRequestOriginPolicy {
  const LocalRequestOriginPolicy();

  LocalRequestOriginDecision authorize(LocalRequestOriginInput input) {
    final host = _authority(input.scheme, input.hostHeader, prefixScheme: true);
    if (host == null ||
        host.port != input.serverPort ||
        !_isLocalHost(host.host, input.allowedHosts)) {
      return _forbidden;
    }

    final originHeader = input.originHeader;
    if (originHeader != null) {
      final origin = _authority(
        input.scheme,
        originHeader,
        prefixScheme: false,
      );
      if (origin == null || origin != host) return _forbidden;
    }
    if (input.fetchSite?.trim().toLowerCase() == 'cross-site') {
      return _forbidden;
    }
    return _allowed;
  }

  _Authority? _authority(
    String defaultScheme,
    String? value, {
    required bool prefixScheme,
  }) {
    if (value == null || value.trim().isEmpty || value.trim() == 'null') {
      return null;
    }
    final raw = prefixScheme
        ? '$defaultScheme://${value.trim()}'
        : value.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme.isEmpty ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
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
        : scheme == 'http'
        ? 80
        : -1;
    return _Authority(scheme, _normalizeHost(uri.host), port);
  }

  bool _isLocalHost(String host, Set<String> allowedHosts) {
    final normalized = _normalizeHost(host);
    if (const {'localhost', '127.0.0.1', '::1'}.contains(normalized)) {
      return true;
    }
    if (allowedHosts.map(_normalizeHost).contains(normalized)) return true;
    final address = InternetAddress.tryParse(normalized);
    return address?.isLoopback ?? false;
  }

  String _normalizeHost(String value) {
    var host = value.trim().toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    return host;
  }

  static const LocalRequestOriginDecision _allowed = (
    allowed: true,
    statusCode: null,
  );
  static const LocalRequestOriginDecision _forbidden = (
    allowed: false,
    statusCode: HttpStatus.forbidden,
  );
}

class _Authority {
  const _Authority(this.scheme, this.host, this.port);

  final String scheme;
  final String host;
  final int port;

  @override
  bool operator ==(Object other) =>
      other is _Authority &&
      scheme == other.scheme &&
      host == other.host &&
      port == other.port;

  @override
  int get hashCode => Object.hash(scheme, host, port);
}
