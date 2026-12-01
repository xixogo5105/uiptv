import 'dart:convert';

import 'desktop_api_gateway_policy.dart';
import 'xtreme_credentials.dart';

/// Account DTO/store behavior isolated from the eventual SQLite repository.
/// The map-backed store is an adapter fixture, not durable persistence.
class DesktopApiAccountStore {
  DesktopApiAccountStore({DesktopApiGatewayPolicy policy = const DesktopApiGatewayPolicy()})
    : _policy = policy;

  final DesktopApiGatewayPolicy _policy;
  final Map<String, Map<String, Object?>> _accounts = {};
  int _nextId = 1;

  String create(Map<String, Object?> fields) {
    final validation = _policy.validateAccountEdit(fields);
    if (validation.status != 200) throw ArgumentError(validation.error);
    final name = (fields['accountName'] as String? ?? '').trim();
    final type = (fields['type'] as String? ?? '').trim();
    if (name.isEmpty || type.isEmpty) {
      throw ArgumentError('accountName and type are required');
    }
    final id = 'account-${_nextId++}';
    _accounts[id] = {
      'dbId': id,
      'accountName': name,
      'type': type,
      for (final field in const [
        'username', 'password', 'url', 'macAddress', 'macAddressList',
        'serialNumber', 'deviceId1', 'deviceId2', 'signature', 'epg',
        'm3u8Path', 'httpMethod', 'timezone',
      ])
        field: fields[field] as String? ?? '',
      'xtremeCredentials': fields['xtremeCredentials'] ?? const <Object?>[],
      'pinToTop': fields['pinToTop'] as bool? ?? false,
      'cacheEnabled': fields['cacheEnabled'] as bool? ?? true,
      'resolveChainAndDeepRedirects':
          fields['resolveChainAndDeepRedirects'] as bool? ?? false,
      'webPlaybackProxy': fields['webPlaybackProxy'] as bool? ?? false,
      'parentalLock': fields['parentalLock'] as bool? ?? false,
      'token': fields['token'] ?? '',
    };
    return id;
  }

  String? seed(Map<String, Object?> fields) {
    final token = fields['token'];
    final withoutToken = Map<String, Object?>.of(fields)..remove('token');
    final id = create(withoutToken);
    _accounts[id]!['token'] = token ?? '';
    return id;
  }

  Map<String, Object?>? details(String id) {
    final account = _accounts[id];
    if (account == null) return null;
    final result = Map<String, Object?>.of(account)..remove('token');
    return result;
  }

  List<Map<String, Object?>> summaries() => [
    for (final account in _accounts.values)
      {
        'dbId': account['dbId'],
        'accountName': account['accountName'],
        'type': account['type'],
        'pinToTop': account['pinToTop'],
        'cacheEnabled': account['cacheEnabled'],
        'webPlaybackProxy': account['webPlaybackProxy'],
      },
  ];

  Map<String, Object?>? update(String id, Map<String, Object?> changes) {
    final account = _accounts[id];
    if (account == null) return null;
    final validation = _policy.validateAccountEdit(
      changes,
      existingAccountType: account['type'] as String?,
    );
    if (validation.status != 200) throw ArgumentError(validation.error);
    for (final entry in changes.entries) {
      account[entry.key] = entry.value;
    }
    if (changes['xtremeCredentials'] is List) {
      const credentials = XtremeCredentials();
      final raw = jsonEncode(changes['xtremeCredentials']);
      final normalized = credentials.parse(raw);
      final selected = credentials.resolveDefault(normalized);
      account['xtremeCredentials'] = jsonDecode(credentials.toJson(normalized));
      if (selected != null) {
        account['username'] = selected.username;
        account['password'] = selected.password;
      }
    }
    account['url'] = _normalizeBaseUrl(account['url'] as String? ?? '');
    return details(id);
  }

  bool delete(String id) => _accounts.remove(id) != null;

  Map<String, Object?> safeMacVerification({
    required String macAddress,
    required bool valid,
    required String expiryDate,
    required String status,
  }) => {
    'macAddress': macAddress.trim(),
    'valid': valid,
    'expiryDate': expiryDate,
    'status': status,
  };

  String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty || uri.path.endsWith('/')) return trimmed;
    return '$trimmed/';
  }
}
