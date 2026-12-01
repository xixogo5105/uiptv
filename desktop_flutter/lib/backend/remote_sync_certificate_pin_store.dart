import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Machine-local, owner-only certificate pins for explicitly trusted Remote
/// Sync peers. Pins are scoped to one hostname and port.
class RemoteSyncCertificatePinStore {
  RemoteSyncCertificatePinStore({File? file}) : file = file ?? _defaultFile() {
    _load();
  }

  final File file;
  final Map<String, String> _pins = {};

  String? fingerprintFor(String host, int port) => _pins[_key(host, port)];

  bool isPinned(String host, int port, String fingerprint) =>
      fingerprintFor(host, port) == normalizeFingerprint(fingerprint);

  void pin(String host, int port, String fingerprint) {
    final key = _key(host, port);
    final normalized = normalizeFingerprint(fingerprint);
    if (!_isSha256Fingerprint(normalized)) {
      throw ArgumentError.value(fingerprint, 'fingerprint', 'Expected SHA-256 fingerprint');
    }
    final previous = _pins[key];
    _pins[key] = normalized;
    try {
      _save();
    } on Object {
      if (previous == null) {
        _pins.remove(key);
      } else {
        _pins[key] = previous;
      }
      rethrow;
    }
  }

  bool remove(String host, int port) {
    final key = _key(host, port);
    final previous = _pins.remove(key);
    if (previous == null) return false;
    try {
      _save();
      return true;
    } on Object {
      _pins[key] = previous;
      rethrow;
    }
  }

  static String normalizeFingerprint(String value) => value
      .replaceAll(':', '')
      .replaceAll(RegExp(r'\s+'), '')
      .toUpperCase();

  String _key(String host, int port) {
    var normalizedHost = host.trim().toLowerCase();
    normalizedHost = normalizedHost.replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    if (normalizedHost.startsWith('[') && normalizedHost.endsWith(']')) {
      normalizedHost = normalizedHost.substring(1, normalizedHost.length - 1);
    }
    if (normalizedHost.isEmpty || port < 1 || port > 65535) {
      throw ArgumentError('A host and valid port are required');
    }
    return '$normalizedHost:$port';
  }

  bool _isSha256Fingerprint(String value) =>
      value.length == 64 && RegExp(r'^[0-9A-F]{64}$').hasMatch(value);

  void _load() {
    try {
      if (!file.existsSync()) return;
      _restrictFile(file.path, '600');
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        if (entry.key is! String || entry.value is! String) continue;
        final fingerprint = normalizeFingerprint(entry.value as String);
        if (_isSha256Fingerprint(fingerprint)) {
          _pins[entry.key as String] = fingerprint;
        }
      }
    } on Object {
      // Malformed or unreadable trust state never grants a pin.
      _pins.clear();
    }
  }

  void _save() {
    final directory = file.parent;
    directory.createSync(recursive: true);
    _restrictDirectory(directory.path);
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final temporary = File('${file.path}.tmp-$suffix');
    try {
      temporary.createSync(exclusive: true);
      _restrictFile(temporary.path, '600');
      temporary.writeAsStringSync(jsonEncode(_pins), flush: true);
      temporary.renameSync(file.path);
      _restrictFile(file.path, '600');
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }

  void _restrictDirectory(String path) {
    if (Platform.isWindows) return;
    final result = Process.runSync('chmod', ['700', path]);
    if (result.exitCode != 0) {
      throw FileSystemException('Unable to restrict certificate pin directory', path);
    }
  }

  void _restrictFile(String path, String mode) {
    if (Platform.isWindows) return;
    final result = Process.runSync('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException('Unable to restrict certificate pin file', path);
    }
  }

  static File _defaultFile() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return File('$home${Platform.pathSeparator}.uiptv'
        '${Platform.pathSeparator}remote-sync-certificate-pins.json');
  }
}
