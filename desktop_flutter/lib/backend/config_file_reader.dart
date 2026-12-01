import 'dart:io';

class ConfigFileReader {
  const ConfigFileReader(this.config);

  final File config;

  Future<String?> readDbPath() async {
    try {
      return (await _readProperties())['db.path'];
    } on IOException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<String?> readThumbnailCachePath() async {
    try {
      final value = (await _readProperties())['thumbnail.tmp.cache.dir'];
      if (value == null || value.trim().isEmpty) return null;
      final path = value.trim();
      if (!_isAbsolutePath(path)) return null;
      return File(path).absolute.path;
    } on IOException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<int> readThumbnailTtlHours() async {
    try {
      final value = (await _readProperties())['thumbnail.cache.ttl'];
      if (value == null || value.trim().isEmpty) return 7 * 24;
      return _parseThumbnailTtlHours(value.trim());
    } on IOException {
      return 7 * 24;
    } on FormatException {
      return 7 * 24;
    }
  }

  Future<Map<String, String>> _readProperties() async {
    final contents = await config.readAsString();
    final properties = <String, String>{};
    for (final rawLine in contents.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trimLeft();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('!')) {
        continue;
      }
      final separator = _findSeparator(line);
      if (separator < 0) continue;
      final key = line.substring(0, separator).trim();
      if (key.isEmpty) continue;
      properties[key] = line.substring(separator + 1).trim();
    }
    return properties;
  }

  int _findSeparator(String line) {
    final equals = line.indexOf('=');
    final colon = line.indexOf(':');
    if (equals < 0) return colon;
    if (colon < 0) return equals;
    return equals < colon ? equals : colon;
  }

  bool _isAbsolutePath(String path) {
    if (Platform.isWindows) {
      return RegExp(r'^(?:[a-zA-Z]:[\\/]|\\\\)').hasMatch(path);
    }
    return path.startsWith('/');
  }

  int _parseThumbnailTtlHours(String value) {
    final hours = value.toUpperCase().endsWith('H');
    final numeric = value.replaceAll(RegExp(r'[^0-9.]'), '');
    if (numeric.isEmpty) return 7 * 24;
    final rounded = double.parse(numeric).round();
    if (hours) return rounded < 1 ? 1 : rounded;
    final dayHours = rounded * 24;
    return dayHours < 24 ? 24 : dayHours;
  }
}
