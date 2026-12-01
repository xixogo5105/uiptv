import 'dart:convert';
import 'dart:io';

typedef LanAccessRequest = ({
  String? remoteAddress,
  bool secure,
  String path,
  String? authorization,
});

typedef LanAccessDecision = ({
  bool allowed,
  int? statusCode,
  String? authenticateChallenge,
  String? retryAfter,
});

class LanAccessPolicy {
  LanAccessPolicy({
    required this.isEnabled,
    required this.isPairingKeyAuthorized,
    required this.nowMilliseconds,
  });

  final bool Function() isEnabled;
  final bool Function(String key) isPairingKeyAuthorized;
  final int Function() nowMilliseconds;
  _FailureWindow? _failureWindow;

  LanAccessDecision authorize(LanAccessRequest request) {
    final address = request.remoteAddress?.trim() ?? '';
    if (_isLoopback(address)) return _allow;
    if (!_isLanEnabled || !request.secure) return _forbidden;
    if (request.path.startsWith('/remote-sync/')) return _allow;
    if (_isAuthorized(request.authorization)) {
      _failureWindow = null;
      return _allow;
    }

    final now = nowMilliseconds();
    final current = _failureWindow;
    final window =
        current == null || now - current.startedAt >= _failureWindowMilliseconds
        ? _FailureWindow(startedAt: now, attempts: 1)
        : current.recordFailure();
    _failureWindow = window;
    if (window.attempts > _maxFailedAttempts) {
      return (
        allowed: false,
        statusCode: 429,
        authenticateChallenge: null,
        retryAfter: '300',
      );
    }
    return (
      allowed: false,
      statusCode: 401,
      authenticateChallenge: 'Basic realm="UIPTV LAN", charset="UTF-8"',
      retryAfter: null,
    );
  }

  bool get _isLanEnabled {
    try {
      return isEnabled();
    } catch (_) {
      return false;
    }
  }

  bool _isAuthorized(String? authorization) {
    if (authorization == null ||
        !authorization.toLowerCase().startsWith('basic ')) {
      return false;
    }
    try {
      final encoded = authorization.substring(6).trim();
      final credentials = utf8.decode(base64.decode(encoded));
      final separator = credentials.indexOf(':');
      if (separator < 0 ||
          credentials.substring(0, separator).toLowerCase() != 'uiptv') {
        return false;
      }
      return isPairingKeyAuthorized(credentials.substring(separator + 1));
    } on FormatException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static bool _isLoopback(String address) {
    if (address.isEmpty) return false;
    if (address.toLowerCase() == 'localhost') return true;
    return InternetAddress.tryParse(address)?.isLoopback ?? false;
  }

  static const _maxFailedAttempts = 5;
  static const _failureWindowMilliseconds = 5 * 60 * 1000;
  static const LanAccessDecision _allow = (
    allowed: true,
    statusCode: null,
    authenticateChallenge: null,
    retryAfter: null,
  );
  static const LanAccessDecision _forbidden = (
    allowed: false,
    statusCode: 403,
    authenticateChallenge: null,
    retryAfter: null,
  );
}

class _FailureWindow {
  const _FailureWindow({required this.startedAt, required this.attempts});

  final int startedAt;
  final int attempts;

  _FailureWindow recordFailure() =>
      _FailureWindow(startedAt: startedAt, attempts: attempts + 1);
}
