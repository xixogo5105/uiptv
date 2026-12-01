/// Shared provider URL and display-text behavior from Java's UiptUtils.
class ProviderUtilities {
  const ProviderUtilities._();

  static bool isValidUrl(String? value) {
    if (value == null) return false;
    try {
      final uri = Uri.parse(value);
      return uri.hasScheme && uri.toString().isNotEmpty;
    } on FormatException {
      return false;
    }
  }

  static bool isValidMacAddress(String? value) =>
      value != null &&
      RegExp(
        r'^(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}$|^[0-9a-f]{4}(?:\.[0-9a-f]{4}){2}$',
        caseSensitive: false,
      ).hasMatch(value);

  static bool isValidXtreamLink(String? value) {
    if (value == null) return false;
    try {
      final uri = Uri.parse(value);
      final query = uri.query.toLowerCase();
      return uri.hasScheme &&
          value.toLowerCase().contains('get.php?') &&
          query.contains('username') &&
          query.contains('password');
    } on FormatException {
      return false;
    }
  }

  static String? pathFromUrl(String? value) {
    if (value == null) return null;
    final index = value.toLowerCase().indexOf('get.php?');
    return index < 0 ? value : value.substring(0, index);
  }

  static String usernameFromUrl(String? value) =>
      _queryParameterOrOriginal(value, 'username');

  static String passwordFromUrl(String? value) =>
      _queryParameterOrOriginal(value, 'password');

  static String nameFromUrl(String? value) {
    if (value == null) return '';
    try {
      final uri = Uri.parse(value);
      if (uri.hasScheme) {
        if (uri.host.isNotEmpty) return uri.host;
        if (uri.pathSegments.isNotEmpty) return uri.pathSegments.last;
      }
    } on FormatException {
      // Keep the source text when a URL cannot be parsed.
    }
    return value;
  }

  static String replaceNonPrintableCharacters(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return String.fromCharCodes(
      value.runes.map((rune) => rune < 0x20 || rune == 0x7f ? 0x20 : rune),
    );
  }

  static String sanitizeStalkerText(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return String.fromCharCodes(value.runes.map(_mapStalkerCodePoint));
  }

  /// [nameExists] stands in for Java's AccountService lookup in these tests.
  static String uniqueNameFromUrl(
    String? value,
    bool Function(String name) nameExists,
  ) {
    final url = value ?? '';
    if (!isValidUrl(url)) return url;
    final base = nameFromUrl(url);
    if (!nameExists(base)) return base;
    for (var suffix = 2; ; suffix++) {
      final candidate = '$base($suffix)';
      if (!nameExists(candidate)) return candidate;
    }
  }

  static String _queryParameterOrOriginal(String? value, String name) {
    if (value == null) return '';
    try {
      return Uri.parse(value).queryParameters[name] ?? value;
    } on FormatException {
      return value;
    }
  }

  static int _mapStalkerCodePoint(int codePoint) {
    if (codePoint >= 0x1d400 && codePoint <= 0x1d419) {
      return 0x41 + codePoint - 0x1d400;
    }
    if (codePoint >= 0x1d41a && codePoint <= 0x1d433) {
      return 0x61 + codePoint - 0x1d41a;
    }
    if (codePoint >= 0x1d7ce && codePoint <= 0x1d7d7) {
      return 0x30 + codePoint - 0x1d7ce;
    }
    if (codePoint >= 0x1f150 && codePoint <= 0x1f169) {
      return 0x41 + codePoint - 0x1f150;
    }
    if (codePoint >= 0x1f170 && codePoint <= 0x1f189) {
      return 0x41 + codePoint - 0x1f170;
    }
    return const {
      0x029c: 0x48,
      0x1d0f: 0x4f,
      0x1d1b: 0x54,
      0x1d07: 0x45,
      0x1d00: 0x41,
      0x029f: 0x4c,
      0x1d18: 0x50,
      0x0280: 0x52,
      0x1d1c: 0x55,
      0x0274: 0x4e,
      0x1d0d: 0x4d,
      0x026a: 0x49,
      0x1d04: 0x43,
      0x1d20: 0x56,
      0x1d05: 0x44,
      0x2776: 0x31,
      0x2777: 0x32,
      0x278c: 0x33,
      0x279f: 0x20,
      0x27a4: 0x20,
      0x27d0: 0x20,
      0x1f511: 0x20,
      0x1f194: 0x20,
      0x1f4dd: 0x20,
      0x1f538: 0x20,
      0x25cf: 0x20,
      0x251c: 0x20,
      0x2500: 0x20,
      0x2502: 0x20,
      0x2570: 0x20,
      0x256d: 0x20,
      0x1f3c1: 0x20,
      0x23f0: 0x20,
      0x1f47d: 0x20,
      0x1f510: 0x20,
      0x1fa62: 0x20,
      0x1f3af: 0x20,
      0x1f4ee: 0x20,
      0x1f310: 0x20,
      0x26d1: 0x20,
      0x1f30d: 0x20,
      0x269c: 0x20,
      0x2620: 0x20,
      0x2605: 0x20,
      0x2606: 0x20,
      0x1f5a5: 0x20,
    }[codePoint] ?? codePoint;
  }
}
