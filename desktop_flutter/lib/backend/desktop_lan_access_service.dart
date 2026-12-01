import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'server_addressing.dart';

/// Machine-local durable storage for Java-compatible LAN pairing preferences.
/// Only the enable flag, salt, and SHA-256 key hash are persisted. The pairing
/// key itself is returned once by [enableAndCreateAccessKey].
class DesktopLanAccessService {
  DesktopLanAccessService({File? preferencesFile})
    : preferencesFile = preferencesFile ?? _defaultPreferencesFile() {
    _load();
  }

  final File preferencesFile;
  final Map<String, String> _preferences = {};
  late final LanAccessSettings _settings = LanAccessSettings(_preferences);

  bool get isEnabled => _settings.isEnabled;

  String enableAndCreateAccessKey() {
    final key = _settings.enableAndCreateAccessKey();
    try {
      _save();
      return key;
    } on Object {
      _settings.disable();
      rethrow;
    }
  }

  void disable() {
    final previous = Map<String, String>.of(_preferences);
    _settings.disable();
    try {
      _save();
    } on Object {
      _preferences
        ..clear()
        ..addAll(previous);
      rethrow;
    }
  }

  bool isAuthorized(String key) => _settings.isAuthorized(key);

  void _load() {
    try {
      if (!preferencesFile.existsSync()) return;
      _restrictFile(preferencesFile.path, '600');
      final value = jsonDecode(preferencesFile.readAsStringSync());
      if (value is! Map) return;
      for (final entry in value.entries) {
        if (entry.key is String && entry.value is String) {
          _preferences[entry.key as String] = entry.value as String;
        }
      }
    } on Object {
      // Missing, unreadable, or malformed preferences fail closed.
      _preferences.clear();
    }
  }

  void _save() {
    final directory = preferencesFile.parent;
    directory.createSync(recursive: true);
    _restrictDirectory(directory.path);
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final temporary = File('${preferencesFile.path}.tmp-$suffix');
    try {
      temporary.createSync(exclusive: true);
      _restrictFile(temporary.path, '600');
      temporary.writeAsStringSync(jsonEncode(_preferences), flush: true);
      temporary.renameSync(preferencesFile.path);
      _restrictFile(preferencesFile.path, '600');
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }

  void _restrictDirectory(String path) {
    if (Platform.isWindows) return;
    final result = Process.runSync('chmod', ['700', path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to restrict LAN settings directory: ${result.stderr}',
        path,
      );
    }
  }

  void _restrictFile(String path, String mode) {
    if (Platform.isWindows) return;
    final result = Process.runSync('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to restrict LAN settings file: ${result.stderr}',
        path,
      );
    }
  }

  static File _defaultPreferencesFile() {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return File(
      '$home${Platform.pathSeparator}.uiptv${Platform.pathSeparator}lan-access.json',
    );
  }
}
