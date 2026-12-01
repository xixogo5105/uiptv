import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

typedef ServerConfiguration = ({
  String? httpPort,
  bool? httpsEnabled,
  String? httpsPort,
});

class ServerAddressing {
  const ServerAddressing({
    required ServerConfiguration Function() readConfiguration,
    required bool Function() lanEnabled,
    List<String> Function()? lanAddresses,
  }) : _readConfiguration = readConfiguration,
       _lanEnabled = lanEnabled,
       _lanAddresses = lanAddresses;

  static const _loopbackHost = '127.0.0.1';
  static const _defaultHttpPort = '8888';
  static const _defaultHttpsPort = '8443';

  final ServerConfiguration Function() _readConfiguration;
  final bool Function() _lanEnabled;
  final List<String> Function()? _lanAddresses;

  String get publishedHost => _loopbackHost;

  List<String> get bindAddresses {
    final addresses = <String>[_loopbackHost];
    if (_isLanEnabled) {
      for (final address in _lanAddresses?.call() ?? const <String>[]) {
        final parsed = InternetAddress.tryParse(address);
        if (parsed == null ||
            parsed.type != InternetAddressType.IPv4 ||
            !_isSiteLocalIpv4(parsed.rawAddress)) {
          continue;
        }
        if (!addresses.contains(parsed.address)) addresses.add(parsed.address);
      }
    }
    return List.unmodifiable(addresses);
  }

  List<String> get httpBindAddresses => const [_loopbackHost];

  String get localUrl => 'http://$publishedHost:$_httpPort';

  String get loopbackUrl => 'http://$_loopbackHost:$_httpPort';

  String get secureLocalUrl => 'https://$publishedHost:$_httpsPort';

  String get secureLoopbackUrl => 'https://$_loopbackHost:$_httpsPort';

  bool get httpsEnabled {
    if (_isLanEnabled) return true;
    try {
      return _readConfiguration().httpsEnabled ?? false;
    } catch (_) {
      return false;
    }
  }

  bool isLocalHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (normalized == 'localhost') return true;
    if (bindAddresses.any((address) => address.toLowerCase() == normalized)) {
      return true;
    }
    final address = InternetAddress.tryParse(normalized);
    return address?.isLoopback ?? false;
  }

  bool get _isLanEnabled {
    try {
      return _lanEnabled();
    } catch (_) {
      return false;
    }
  }

  String get _httpPort => _configuredPort(https: false);

  String get _httpsPort => _configuredPort(https: true);

  String _configuredPort({required bool https}) {
    try {
      final config = _readConfiguration();
      final configured = https ? config.httpsPort : config.httpPort;
      if (configured != null && configured.trim().isNotEmpty) {
        return configured.trim();
      }
    } catch (_) {
      // Use the default port when the local configuration is unavailable.
    }
    return https ? _defaultHttpsPort : _defaultHttpPort;
  }

  static bool _isSiteLocalIpv4(List<int> bytes) =>
      bytes.length == 4 &&
      (bytes[0] == 10 ||
          (bytes[0] == 172 && (bytes[1] & 0xf0) == 16) ||
          (bytes[0] == 192 && bytes[1] == 168));
}

class LanAccessSettings {
  LanAccessSettings(this._preferences);

  final Map<String, String> _preferences;
  static const _enabledKey = 'lanAccessEnabled';
  static const _saltKey = 'lanAccessKeySalt';
  static const _hashKey = 'lanAccessKeyHash';

  bool get isEnabled => _preferences[_enabledKey]?.toLowerCase() == 'true';

  String enableAndCreateAccessKey() {
    final random = Random.secure();
    final token = List<int>.generate(32, (_) => random.nextInt(256));
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = _hash(salt, token);
    final key = base64Url.encode(token).replaceAll('=', '');
    try {
      _preferences[_saltKey] = base64.encode(salt);
      _preferences[_hashKey] = base64.encode(hash);
      _preferences[_enabledKey] = 'true';
      return key;
    } catch (_) {
      _preferences.remove(_enabledKey);
      _preferences.remove(_saltKey);
      _preferences.remove(_hashKey);
      rethrow;
    } finally {
      token.fillRange(0, token.length, 0);
      salt.fillRange(0, salt.length, 0);
      hash.fillRange(0, hash.length, 0);
    }
  }

  bool isAuthorized(String key) {
    if (!isEnabled || key.length != 43) return false;
    List<int> token;
    List<int> salt;
    List<int> expected;
    try {
      token = base64Url.decode(base64Url.normalize(key));
      salt = base64.decode(_preferences[_saltKey] ?? '');
      expected = base64.decode(_preferences[_hashKey] ?? '');
    } on FormatException {
      return false;
    }
    final actual = _hash(salt, token);
    try {
      return token.length == 32 &&
          expected.length == 32 &&
          _constantTimeEquals(expected, actual);
    } finally {
      token.fillRange(0, token.length, 0);
      salt.fillRange(0, salt.length, 0);
      expected.fillRange(0, expected.length, 0);
      actual.fillRange(0, actual.length, 0);
    }
  }

  void disable() {
    _preferences.remove(_enabledKey);
    _preferences.remove(_saltKey);
    _preferences.remove(_hashKey);
  }

  static List<int> _hash(List<int> salt, List<int> token) =>
      sha256.convert([...salt, ...token]).bytes;

  static bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    var difference = 0;
    for (var index = 0; index < first.length; index++) {
      difference |= first[index] ^ second[index];
    }
    return difference == 0;
  }
}
