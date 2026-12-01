
import 'ordinal_label_data.dart';

enum UtilityAccountAction { live, vod, series }

enum UtilityAccountType { xtremeApi, stalkerPortal, m3u }

class UtilityAccount {
  const UtilityAccount({
    required this.action,
    required this.url,
    required this.username,
    required this.password,
    this.serverPortalUrl,
    this.httpMethod,
  });

  final UtilityAccountAction action;
  final String url;
  final String username;
  final String password;
  final String? serverPortalUrl;
  final String? httpMethod;
}

class StringUtilsContract {
  const StringUtilsContract();

  UtilityAccountType accountTypeByDisplay(String value) {
    switch (value.trim().toLowerCase()) {
      case 'xtreme api':
        return UtilityAccountType.xtremeApi;
      case 'stalker portal':
        return UtilityAccountType.stalkerPortal;
      case 'm3u8 local':
      case 'm3u8 url':
        return UtilityAccountType.m3u;
      default:
        throw ArgumentError('Unknown account type display: $value');
    }
  }

  String? safeGetString(Object? value, String key) {
    try {
      if (value is Map) {
        final found = value[key];
        return found == null ? null : '$found';
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  String safeJson(Object? value) {
    if (value == null) return '';
    return value
        .toString()
        .replaceAll(RegExp(r'[\x00-\x1f]'), '')
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"');
  }

  String nullSafeEncode(String value) =>
      Uri.encodeQueryComponent(isBlank(value) ? '' : value);

  int length(String? value) => value?.length ?? 0;

  bool isBlank(String? value) => value == null || value.trim().isEmpty;

  bool isNotBlank(String? value) => !isBlank(value);

  List<String> split(String? value) {
    if (isBlank(value)) return const [];
    final parts = value!.split(' ');
    while (parts.isNotEmpty && parts.last.isEmpty) {
      parts.removeLast();
    }
    return parts;
  }

  String safeUtf(String value) => value.trim();

  String xtremeStreamUrl(UtilityAccount account, String id, String extension) {
    final username = Uri.encodeQueryComponent(account.username);
    final password = Uri.encodeQueryComponent(account.password);
    final base = account.url;
    switch (account.action) {
      case UtilityAccountAction.vod:
        return '${base}movie/$username/$password/$id.$extension';
      case UtilityAccountAction.series:
        return '${base}series/$username/$password/$id.$extension';
      case UtilityAccountAction.live:
        return '$base$username/$password/$id';
    }
  }
}

class LocalizedNumberLabelResolver {
  const LocalizedNumberLabelResolver._();

  static String formatSeasonLabel(String value, String languageTag) =>
      _format('season', value, languageTag);
  static String formatEpisodeLabel(String value, String languageTag) =>
      _format('episode', value, languageTag);
  static String formatTabLabel(String value, String? languageTag) =>
      _format('tab', value, languageTag);

  static String _format(String prefix, String value, String? languageTag) {
    final number = int.tryParse(value.trim());
    if (number == null || number <= 0 || languageTag == null) return '';
    final language = languageTag.split(RegExp('[-_]')).first.toLowerCase();
    if (language.isEmpty) return '';
    return ordinalLabelData[language]?['$prefix.$number'] ?? '';
  }
}

class UiptUtilsContract {
  const UiptUtilsContract();

  String replaceAllNonPrintableChars(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return String.fromCharCodes(value.runes.map((rune) =>
        rune < 0x20 || (rune >= 0x7f && rune <= 0x9f) ? 0x20 : rune));
  }

  bool isValidUrl(String value) {
    try {
      final uri = Uri.parse(value);
      return uri.hasScheme && uri.host.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  bool isValidMacAddress(String value) => RegExp(
    r'^(?:([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}|[0-9a-fA-F]{4}\.[0-9a-fA-F]{4}\.[0-9a-fA-F]{4})$',
  ).hasMatch(value);

  String getPathFromUrl(String value) {
    final index = value.indexOf('get.php?');
    return index < 0 ? value : value.substring(0, index);
  }

  String getUserNameFromUrl(String value) =>
      _queryValue(value, 'username') ?? value;

  String getPasswordFromUrl(String value) =>
      _queryValue(value, 'password') ?? value;

  String getNameFromUrl(String value) {
    if (value.trim().isEmpty || RegExp(r'\s').hasMatch(value)) return value;
    try {
      final uri = Uri.parse(value);
      if (uri.host.isNotEmpty) return uri.host;
      if (uri.path.isNotEmpty) {
        final name = uri.path.split('/').where((part) => part.isNotEmpty).lastOrNull;
        if (name != null) return name;
      }
    } catch (_) {
      // Keep the original string when URL parsing fails.
    }
    return value;
  }

  bool isUrlValidXtremeLink(String value) {
    if (!isValidUrl(value)) return false;
    try {
      final uri = Uri.parse(value);
      final lower = value.toLowerCase();
      final query = uri.query.toLowerCase();
      return lower.contains('get.php?') &&
          query.contains('username') &&
          query.contains('password');
    } catch (_) {
      return false;
    }
  }

  String sanitizeStalkerText(String value) {
    const special = <int, int>{
      0x029c: 0x48, 0x1d0f: 0x4f, 0x1d1b: 0x54, 0x1d07: 0x45,
      0x1d00: 0x41, 0x029f: 0x4c, 0x1d18: 0x50, 0x0280: 0x52,
      0x1d1c: 0x55, 0x0274: 0x4e, 0x1d0d: 0x4d, 0x026a: 0x49,
      0x1d04: 0x43, 0x1d20: 0x56, 0x1d05: 0x44, 0x2776: 0x31,
      0x2777: 0x32, 0x278c: 0x33, 0x279f: 0x20, 0x27a4: 0x20,
      0x27d0: 0x20, 0x1f511: 0x20, 0x1f194: 0x20, 0x1f4dd: 0x20,
      0x1f538: 0x20, 0x25cf: 0x20, 0x251c: 0x20, 0x2500: 0x20,
      0x2502: 0x20, 0x2570: 0x20, 0x256d: 0x20, 0x1f3c1: 0x20,
      0x23f0: 0x20, 0x1f47d: 0x20, 0x1f510: 0x20, 0x1fa62: 0x20,
      0x1f3af: 0x20, 0x1f4ee: 0x20, 0x1f310: 0x20, 0x26d1: 0x20,
      0x1f30d: 0x20, 0x269c: 0x20, 0x2620: 0x20, 0x2605: 0x20,
      0x2606: 0x20, 0x1f5a5: 0x20,
    };
    if (value.trim().isEmpty) return '';
    return String.fromCharCodes(value.runes.map((rune) {
      if (rune >= 0x1d400 && rune <= 0x1d419) return 0x41 + rune - 0x1d400;
      if (rune >= 0x1d41a && rune <= 0x1d433) return 0x61 + rune - 0x1d41a;
      if (rune >= 0x1d7ce && rune <= 0x1d7d7) return 0x30 + rune - 0x1d7ce;
      if (rune >= 0x1f150 && rune <= 0x1f169) return 0x41 + rune - 0x1f150;
      if (rune >= 0x1f170 && rune <= 0x1f189) return 0x41 + rune - 0x1f170;
      return special[rune] ?? rune;
    }));
  }

  String? _queryValue(String value, String name) {
    try {
      return Uri.parse(value).queryParameters[name];
    } catch (_) {
      return null;
    }
  }
}

enum FetchServerType { portal }

extension FetchServerTypeLoader on FetchServerType {
  String get loader => this == FetchServerType.portal ? 'portal.php' : 'load.php?';
}

typedef UtilityRequestSender = String Function({
  required String url,
  required Map<String, Object?> body,
  required String method,
});

class FetchApiContract {
  const FetchApiContract();

  String fetch(
    Map<String, Object?> body,
    UtilityAccount account, {
    required UtilityRequestSender sendRequest,
  }) {
    final base = _resolveBaseUrl(account);
    final method = (account.httpMethod ?? 'GET').trim().isEmpty
        ? 'GET'
        : account.httpMethod!.trim().toUpperCase();
    final isPost = method == 'POST';
    var url = base;
    var requestBody = body;
    if (!isPost && body.isNotEmpty) {
      final query = body.entries
          .map((entry) => '${entry.key}=${Uri.encodeQueryComponent(entry.value?.toString() ?? '')}')
          .join('&');
      url = '$url?$query';
      requestBody = const {};
    }
    return sendRequest(url: url, body: requestBody, method: method);
  }

  bool nullSafeBoolean(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is bool) return value;
    if (value is String) return value.toLowerCase() == 'true';
    return false;
  }

  int nullSafeInteger(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? -1;
  }

  String nullSafeString(Map<String, Object?> json, String key) =>
      json[key] is String ? json[key]! as String : '';

  String _resolveBaseUrl(UtilityAccount account) {
    var candidate = account.serverPortalUrl?.trim();
    if (candidate == null || candidate.isEmpty) candidate = account.url.trim();
    if (candidate.isEmpty) return '';
    if (!candidate.contains('://')) candidate = 'http://$candidate';
    try {
      final uri = Uri.parse(candidate);
      if (uri.host.isEmpty) return '';
      final path = uri.path.toLowerCase();
      if (path.endsWith('portal.php') || path.endsWith('load.php')) {
        return candidate;
      }
      return candidate.endsWith('/') ? '${candidate}portal.php' : '$candidate/portal.php';
    } on FormatException {
      return '';
    }
  }
}

class UtilityHttpResult {
  const UtilityHttpResult({
    required this.statusCode,
    required this.body,
    required this.requestHeaders,
    required this.responseHeaders,
  });

  final int statusCode;
  final String body;
  final Map<String, List<String>> requestHeaders;
  final Map<String, List<String>> responseHeaders;
}

class UtilityHttpRequestOptions {
  const UtilityHttpRequestOptions({
    required this.followRedirects,
    required this.readBody,
    required this.connectTimeoutSeconds,
    required this.connectionRequestTimeoutSeconds,
    required this.responseTimeoutSeconds,
  });

  final bool followRedirects;
  final bool readBody;
  final int connectTimeoutSeconds;
  final int connectionRequestTimeoutSeconds;
  final int responseTimeoutSeconds;

  static UtilityHttpRequestOptions defaults() =>
      const UtilityHttpRequestOptions(
        followRedirects: true,
        readBody: true,
        connectTimeoutSeconds: 0,
        connectionRequestTimeoutSeconds: 0,
        responseTimeoutSeconds: 0,
      );
}

class HttpUtilContract {
  const HttpUtilContract();

  Uri toSafeUri(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return Uri.parse('http://localhost/empty-url-fallback');
    final safe = trimmed.replaceAll('|', '%7C');
    return Uri.parse(safe);
  }

  String safeMethod(String? value) =>
      value == null || value.trim().isEmpty ? 'GET' : value.trim().toUpperCase();
  String getFinalUri(Uri requestUri, List<Uri> redirects) =>
      redirects.isEmpty || redirects.length > 6
          ? requestUri.toString()
          : redirects.last.toString();
}
