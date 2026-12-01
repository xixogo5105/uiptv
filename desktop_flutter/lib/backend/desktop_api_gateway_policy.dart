import 'dart:io';

class GatewayPolicyResult {
  const GatewayPolicyResult(this.status, {this.allow, this.error});

  final int status;
  final String? allow;
  final String? error;
}

/// Request validation shared by the desktop v1 gateway's non-persistence paths.
class DesktopApiGatewayPolicy {
  const DesktopApiGatewayPolicy();

  static const accountEditFields = <String>{
    'accountName', 'type', 'username', 'password', 'xtremeCredentials', 'url',
    'macAddress', 'macAddressList', 'serialNumber', 'deviceId1', 'deviceId2',
    'signature', 'epg', 'm3u8Path', 'httpMethod', 'timezone', 'pinToTop',
    'cacheEnabled', 'resolveChainAndDeepRedirects', 'webPlaybackProxy',
    'parentalLock',
  };
  static const _accountStringFields = <String>{
    'accountName', 'type', 'username', 'password', 'url', 'macAddress',
    'macAddressList', 'serialNumber', 'deviceId1', 'deviceId2', 'signature',
    'epg', 'm3u8Path', 'httpMethod', 'timezone',
  };
  static const _accountBooleanFields = <String>{
    'pinToTop', 'cacheEnabled', 'resolveChainAndDeepRedirects',
    'webPlaybackProxy', 'parentalLock',
  };

  GatewayPolicyResult requireMethod(String method, Set<String> allowed) {
    if (allowed.any((candidate) => candidate.toLowerCase() == method.toLowerCase())) {
      return const GatewayPolicyResult(200);
    }
    return GatewayPolicyResult(405, allow: allowed.join(','));
  }

  GatewayPolicyResult verifyMac({
    required String method,
    required String accountType,
  }) {
    final methodResult = requireMethod(method, const {'POST'});
    if (methodResult.status != 200) return methodResult;
    if (accountType != 'STALKER_PORTAL') {
      return const GatewayPolicyResult(
        400,
        error: 'MAC verification is only supported for Stalker Portal accounts',
      );
    }
    return const GatewayPolicyResult(200);
  }

  GatewayPolicyResult validateAccountEdit(
    Map<String, Object?> body, {
    String? existingAccountType,
  }) {
    if (!accountEditFields.containsAll(body.keys)) {
      return const GatewayPolicyResult(400, error: 'Unsupported account field');
    }
    for (final field in _accountStringFields) {
      if (body.containsKey(field) && body[field] is! String) {
        return GatewayPolicyResult(400, error: '$field must be a string');
      }
    }
    for (final field in _accountBooleanFields) {
      if (body.containsKey(field) && body[field] is! bool) {
        return GatewayPolicyResult(400, error: '$field must be a boolean');
      }
    }
    final accountType = body['type'] as String? ?? existingAccountType;
    if (body.containsKey('xtremeCredentials') &&
        (accountType != 'XTREME_API' || body['xtremeCredentials'] is! List)) {
      return const GatewayPolicyResult(
        400,
        error: 'xtremeCredentials require an Xtreme account and a JSON array',
      );
    }
    return const GatewayPolicyResult(200);
  }

  GatewayPolicyResult validateCategoryRemoval(List<Object?> categoryIds) {
    if (categoryIds.isEmpty || categoryIds.any((id) => id is! String || id.trim().isEmpty)) {
      return const GatewayPolicyResult(400, error: 'Category IDs must be non-empty strings');
    }
    if (categoryIds.any((id) => (id as String).trim().toLowerCase() == 'all')) {
      return const GatewayPolicyResult(400, error: 'The All category cannot be removed');
    }
    return const GatewayPolicyResult(200);
  }

  GatewayPolicyResult validateBulkImport({
    required String sourceType,
    required String data,
    Map<String, Object?> options = const {},
  }) {
    if (sourceType.trim().isEmpty || data.trim().isEmpty) {
      return const GatewayPolicyResult(400, error: 'sourceType and data are required');
    }
    final normalizedType = sourceType.trim().toLowerCase();
    if (!const {'stalker', 'stalker portal', 'xtreme', 'm3u', 'm3u8', 'm3u playlists'}.contains(normalizedType)) {
      return const GatewayPolicyResult(400, error: 'Unsupported account source type');
    }
    const optionFields = {
      'groupAccounts', 'convertM3uToXtreme', 'startVerificationAfterParsing',
    };
    if (!optionFields.containsAll(options.keys) ||
        options.values.any((value) => value is! bool)) {
      return const GatewayPolicyResult(400, error: 'Import options must be boolean');
    }
    return const GatewayPolicyResult(200);
  }

  int validateServerPort(Object? value) {
    if (value is! String) return 400;
    final port = int.tryParse(value.trim());
    return port != null && port >= 1 && port <= 65535 ? 200 : 400;
  }

  String redactLog(String message) {
    var safe = message.replaceAllMapped(
      RegExp(r'([?&](?:username|password|token|auth|api_key|key|mac)=)[^&\s]+', caseSensitive: false),
      (match) => '${match[1]}[redacted]',
    );
    safe = safe.replaceAllMapped(
      RegExp(r'\b(password|token|authorization|cookie|secret)\s*[:=]\s*([^\s,;&]+)', caseSensitive: false),
      (match) => '${match[1]}=[redacted]',
    );
    return safe.replaceAllMapped(
      RegExp(r'(https?://)[^/@\s:]+:[^/@\s]+@', caseSensitive: false),
      (match) => '${match[1]}[redacted]@',
    );
  }

  Map<String, String> aboutMetadata({
    String version = const String.fromEnvironment(
      'UIPTV_VERSION',
      defaultValue: 'unknown',
    ),
    String? runtimeVersion,
  }) => {
    'version': version,
    'runtimeVersion': runtimeVersion ?? Platform.version,
    'projectUrl': 'https://github.com/xixogo5105/uiptv',
  };
}

class DesktopApiLogBuffer {
  DesktopApiLogBuffer({DesktopApiGatewayPolicy policy = const DesktopApiGatewayPolicy(), this.maxLines = 2000})
    : _policy = policy;

  final DesktopApiGatewayPolicy _policy;
  final int maxLines;
  final List<String> _lines = [];

  void append(String message) {
    _lines.add(_policy.redactLog(message));
    if (_lines.length > maxLines) _lines.removeRange(0, _lines.length - maxLines);
  }

  List<String> readAll() => List.unmodifiable(_lines);
  void clear() => _lines.clear();
}

