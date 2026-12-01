import 'dart:convert';

import 'account_resolver.dart';
import 'desktop_api_gateway_policy.dart';
import 'desktop_api_v1_dtos.dart';
import 'sqlite_database.dart';
import 'xtreme_credentials.dart';

/// Durable account operations for the Desktop API.
///
/// This store deliberately receives the already initialized application
/// database. It never falls back to the map-backed contract fixture used by
/// migration tests.
class SqliteDesktopApiAccountStore {
  factory SqliteDesktopApiAccountStore({
    required SqliteDatabase database,
    DesktopApiGatewayPolicy policy = const DesktopApiGatewayPolicy(),
  }) => SqliteDesktopApiAccountStore._(database, policy);

  SqliteDesktopApiAccountStore._(this._database, this._policy);

  static const _stringFields = <String, String>{
    'accountName': 'accountName',
    'username': 'username',
    'password': 'password',
    'url': 'url',
    'macAddress': 'macAddress',
    'macAddressList': 'macAddressList',
    'serialNumber': 'serialNumber',
    'deviceId1': 'deviceId1',
    'deviceId2': 'deviceId2',
    'signature': 'signature',
    'epg': 'epg',
    'm3u8Path': 'm3u8Path',
    'httpMethod': 'httpMethod',
    'timezone': 'timezone',
  };
  static const _booleanFields = <String, String>{
    'pinToTop': 'pinToTop',
    'cacheEnabled': 'cacheEnabled',
    'resolveChainAndDeepRedirects': 'resolveChainAndDeepRedirects',
    'webPlaybackProxy': 'webPlaybackProxy',
    'parentalLock': 'parentalLock',
  };
  static const _types = <String>{
    'STALKER_PORTAL',
    'M3U8_LOCAL',
    'M3U8_URL',
    'XTREME_API',
  };

  final SqliteDatabase _database;
  final DesktopApiGatewayPolicy _policy;

  List<Map<String, Object?>> summaries() {
    final rows = _database.query(
      'SELECT id, accountName, type, pinToTop, cacheEnabled, webPlaybackProxy '
      'FROM Account ORDER BY pinToTop DESC, id',
    );
    final resolved = const AccountResolver().resolveAccounts([
      for (final row in rows)
        AccountResolverSource(
          accountName: _string(row['accountName']),
          databaseId: '${row['id'] ?? ''}',
          providerType: _string(row['type']),
          pinToTop: _boolean(row['pinToTop']),
          webPlaybackProxy: _boolean(row['webPlaybackProxy']),
          cacheEnabled: _boolean(row['cacheEnabled'], defaultValue: true),
        ),
    ]);
    return [
      for (var index = 0; index < rows.length; index++)
        _accountSummary(rows[index], resolved[index]),
    ];
  }

  Map<String, Object?> _accountSummary(
    Map<String, Object?> account,
    AccountResolverRow resolved,
  ) {
    final accountId = '${account['id'] ?? ''}';
    final cacheEnabled = _boolean(account['cacheEnabled'], defaultValue: true);
    var categoryCount = 0;
    if (cacheEnabled) {
      categoryCount = _count(
        'SELECT COUNT(*) FROM Category WHERE accountId = ?',
        [accountId],
      );
      if (const {'STALKER_PORTAL', 'XTREME_API'}.contains(account['type'])) {
        categoryCount += _count(
          'SELECT COUNT(*) FROM VodCategory WHERE accountId = ?',
          [accountId],
        );
        categoryCount += _count(
          'SELECT COUNT(*) FROM SeriesCategory WHERE accountId = ?',
          [accountId],
        );
      }
    }
    final channelCount = _count(
      'SELECT COUNT(*) FROM Channel WHERE categoryId IN '
      '(SELECT id FROM Category WHERE accountId = ?)',
      [accountId],
    );
    final infoRows = _database.query(
      'SELECT expireDate, accountStatus FROM AccountInfo WHERE accountId = ?',
      [accountId],
    );
    final expiry = _expirySummary(
      infoRows.isEmpty ? null : _string(infoRows.single['expireDate']),
    );
    final rawStatus = infoRows.isEmpty
        ? ''
        : _string(infoRows.single['accountStatus']).trim().toLowerCase();
    final accountStatus = const {'active', 'suspended'}.contains(rawStatus)
        ? rawStatus
        : '';
    return const DesktopApiV1Dtos().accountSummary(
      DesktopApiV1AccountSummaryInput(
        databaseId: accountId,
        accountName: resolved.accountName,
        type: resolved.providerType,
        username: '',
        pinToTop: resolved.pinToTop,
        cacheEnabled: resolved.cacheEnabled,
        webPlaybackProxy: resolved.webPlaybackProxy,
        categoryCount: categoryCount,
        channelCount: channelCount,
        expiryDate: expiry.date,
        expiryState: expiry.state,
        accountStatus: accountStatus,
        pinSvgHeadPath: resolved.pinSvgHeadPath,
        pinSvgStemPath: resolved.pinSvgStemPath,
        pinSvgHeadFill: resolved.pinSvgHeadFill,
        pinSvgStemFill: resolved.pinSvgStemFill,
        pinSvgViewBox: resolved.pinSvgViewBox,
        pinSvgScale: resolved.pinSvgScale,
      ),
    );
  }

  _ExpirySummary _expirySummary(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty || value.startsWith('0000-00-00')) {
      return const _ExpirySummary('', 'unknown');
    }
    final digits = value.replaceAll(RegExp(r'\D'), '');
    DateTime? dateTime;
    if (digits.length == 10 || digits.length == 13) {
      final epoch = int.tryParse(digits);
      if (epoch != null) {
        dateTime = DateTime.fromMillisecondsSinceEpoch(
          digits.length == 13 ? epoch : epoch * 1000,
          isUtc: true,
        ).toLocal();
      }
    }
    dateTime ??= DateTime.tryParse(value);
    dateTime ??= _parseSlashExpiry(value);
    dateTime ??= _parseNamedExpiry(value);
    if (dateTime == null) return const _ExpirySummary('', 'unknown');

    final remainingDays = dateTime.difference(DateTime.now()).inDays;
    final state = remainingDays < 0
        ? 'expired'
        : remainingDays <= 7
        ? 'warning'
        : 'ok';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final year = (dateTime.year % 100).toString().padLeft(2, '0');
    return _ExpirySummary(
      '${dateTime.day} ${months[dateTime.month - 1]} $year',
      state,
    );
  }

  DateTime? _parseSlashExpiry(String value) {
    final yearFirst = RegExp(
      r'^(\d{4})/(\d{1,2})/(\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(value);
    if (yearFirst != null) {
      return _validDate(
        int.parse(yearFirst[1]!),
        int.parse(yearFirst[2]!),
        int.parse(yearFirst[3]!),
        int.tryParse(yearFirst[4] ?? '') ?? 0,
        int.tryParse(yearFirst[5] ?? '') ?? 0,
        int.tryParse(yearFirst[6] ?? '') ?? 0,
      );
    }
    final match = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(value);
    if (match == null) return null;
    final first = int.parse(match[1]!);
    final second = int.parse(match[2]!);
    final year = int.parse(match[3]!);
    final hour = int.tryParse(match[4] ?? '') ?? 0;
    final minute = int.tryParse(match[5] ?? '') ?? 0;
    final secondPart = int.tryParse(match[6] ?? '') ?? 0;
    final monthFirst = _validDate(
      year,
      first,
      second,
      hour,
      minute,
      secondPart,
    );
    if (monthFirst != null) return monthFirst;
    return _validDate(year, second, first, hour, minute, secondPart);
  }

  DateTime? _parseNamedExpiry(String value) {
    final match = RegExp(
      r'^([A-Za-z]+)\s+(\d{1,2}),\s*(\d{4})(?:,\s*(\d{1,2}):(\d{2})\s*(AM|PM))?$',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) return null;
    const monthNames = {
      'jan': 1,
      'january': 1,
      'feb': 2,
      'february': 2,
      'mar': 3,
      'march': 3,
      'apr': 4,
      'april': 4,
      'may': 5,
      'jun': 6,
      'june': 6,
      'jul': 7,
      'july': 7,
      'aug': 8,
      'august': 8,
      'sep': 9,
      'sept': 9,
      'september': 9,
      'oct': 10,
      'october': 10,
      'nov': 11,
      'november': 11,
      'dec': 12,
      'december': 12,
    };
    final month = monthNames[match[1]!.toLowerCase()];
    if (month == null) return null;
    var hour = int.tryParse(match[4] ?? '') ?? 0;
    if (match[6]?.toUpperCase() == 'PM' && hour < 12) hour += 12;
    if (match[6]?.toUpperCase() == 'AM' && hour == 12) hour = 0;
    return _validDate(
      int.parse(match[3]!),
      month,
      int.parse(match[2]!),
      hour,
      int.tryParse(match[5] ?? '') ?? 0,
      0,
    );
  }

  DateTime? _validDate(
    int year,
    int month,
    int day,
    int hour,
    int minute,
    int second,
  ) {
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31 ||
        hour > 23 ||
        minute > 59 ||
        second > 59) {
      return null;
    }
    final result = DateTime(year, month, day, hour, minute, second);
    return result.year == year && result.month == month && result.day == day
        ? result
        : null;
  }

  int _count(String sql, List<Object?> parameters) =>
      (_database.query(sql, parameters).single.values.single as num).toInt();

  Map<String, Object?>? details(String databaseId) {
    final id = _parseId(databaseId);
    if (id == null) return null;
    final rows = _database.query('SELECT * FROM Account WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    final credentials = const XtremeCredentials().parse(
      _string(row['xtremeCredentialsJson']),
    );
    return {
      'dbId': '${row['id'] ?? ''}',
      'accountName': _string(row['accountName']),
      'type': _string(row['type']),
      'username': _string(row['username']),
      'password': _string(row['password']),
      'xtremeCredentials': [
        for (final credential in credentials)
          {
            'username': credential.username,
            'password': credential.password,
            'default': credential.isDefault,
          },
      ],
      'url': _string(row['url']),
      'macAddress': _string(row['macAddress']),
      'macAddressList': _string(row['macAddressList']),
      'serialNumber': _string(row['serialNumber']),
      'deviceId1': _string(row['deviceId1']),
      'deviceId2': _string(row['deviceId2']),
      'signature': _string(row['signature']),
      'epg': _string(row['epg']),
      'm3u8Path': _string(row['m3u8Path']),
      'httpMethod': _nonBlank(row['httpMethod'], fallback: 'GET'),
      'timezone': _nonBlank(row['timezone'], fallback: 'Europe/London'),
      'pinToTop': _boolean(row['pinToTop']),
      'cacheEnabled': _boolean(row['cacheEnabled'], defaultValue: true),
      'resolveChainAndDeepRedirects': _boolean(
        row['resolveChainAndDeepRedirects'],
      ),
      'webPlaybackProxy': _boolean(row['webPlaybackProxy']),
      'parentalLock': _boolean(row['parentalLock'], defaultValue: true),
    };
  }

  Map<String, Object?>? stalkerVerificationContext(String databaseId) {
    final id = _parseId(databaseId);
    if (id == null) return null;
    final rows = _database.query(
      'SELECT id, accountName, type, url, serverPortalUrl, macAddress, '
      'macAddressList, serialNumber, deviceId1, deviceId2, signature, '
      'httpMethod, timezone FROM Account WHERE id = ? LIMIT 1',
      [id],
    );
    return rows.isEmpty ? null : Map<String, Object?>.unmodifiable(rows.single);
  }

  String create(Map<String, Object?> fields) {
    final normalized = _validateAndNormalize(fields);
    final accountName = normalized['accountName'] as String;
    final existing = _database.query(
      'SELECT id FROM Account WHERE accountName = ?',
      [accountName],
    );
    if (existing.isNotEmpty) {
      final id = (existing.single['id'] as num).toInt();
      _write(id, normalized);
      return '$id';
    }
    _insert(normalized);
    return '${_database.lastInsertRowId}';
  }

  void _insert(Map<String, Object?> normalized) {
    final columns = <String>[
      'accountName',
      'username',
      'password',
      'xtremeCredentialsJson',
      'url',
      'macAddress',
      'macAddressList',
      'serialNumber',
      'deviceId1',
      'deviceId2',
      'signature',
      'epg',
      'm3u8Path',
      'type',
      'pinToTop',
      'resolveChainAndDeepRedirects',
      'webPlaybackProxy',
      'httpMethod',
      'timezone',
      'parentalLock',
      'cacheEnabled',
    ];
    _database.execute(
      'INSERT INTO Account (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')})',
      [for (final column in columns) normalized[column]],
    );
  }

  Map<String, Object?>? update(
    String databaseId,
    Map<String, Object?> changes,
  ) {
    final id = _parseId(databaseId);
    if (id == null) return null;
    final previous = details(databaseId);
    if (previous == null) return null;
    final merged = Map<String, Object?>.of(previous)..addAll(changes);
    final normalized = _validateAndNormalize(
      changes,
      existingAccountType: previous['type'] as String?,
      base: merged,
    );
    _write(id, normalized);
    return details(databaseId);
  }

  void _write(int id, Map<String, Object?> normalized) {
    final columns = <String>[
      'accountName',
      'username',
      'password',
      'xtremeCredentialsJson',
      'url',
      'macAddress',
      'macAddressList',
      'serialNumber',
      'deviceId1',
      'deviceId2',
      'signature',
      'epg',
      'm3u8Path',
      'type',
      'pinToTop',
      'resolveChainAndDeepRedirects',
      'webPlaybackProxy',
      'httpMethod',
      'timezone',
      'parentalLock',
      'cacheEnabled',
    ];
    _database.execute(
      'UPDATE Account SET ${columns.map((column) => '$column = ?').join(', ')} '
      'WHERE id = ?',
      [
        ...[for (final column in columns) normalized[column]],
        id,
      ],
    );
  }

  bool delete(String databaseId) {
    final id = _parseId(databaseId);
    if (id == null) return false;
    return _database.execute('DELETE FROM Account WHERE id = ?', [id]) == 1;
  }

  Map<String, Object?> _validateAndNormalize(
    Map<String, Object?> fields, {
    String? existingAccountType,
    Map<String, Object?>? base,
  }) {
    final validation = _policy.validateAccountEdit(
      fields,
      existingAccountType: existingAccountType,
    );
    if (validation.status != 200) throw ArgumentError(validation.error);

    final result = <String, Object?>{
      for (final field in _stringFields.keys)
        field: base?[field] as String? ?? fields[field] as String? ?? '',
      'type': base?['type'] as String? ?? fields['type'] as String? ?? '',
      'xtremeCredentials':
          base?['xtremeCredentials'] ?? fields['xtremeCredentials'] ?? const [],
      for (final field in _booleanFields.keys)
        field:
            base?[field] as bool? ??
            fields[field] as bool? ??
            (field == 'cacheEnabled' || field == 'parentalLock'),
    };
    result['accountName'] = (result['accountName'] as String).trim();
    result['type'] = (result['type'] as String).trim();
    if ((result['accountName'] as String).isEmpty ||
        !(result['type'] as String).isNotEmpty) {
      throw ArgumentError('accountName and type are required');
    }
    if (!_types.contains(result['type'])) {
      throw ArgumentError('Unknown account type');
    }

    final rawCredentials = result['xtremeCredentials'];
    var credentialsJson = '';
    if (rawCredentials is List && rawCredentials.isNotEmpty) {
      final credentialsWereProvided =
          base == null || fields.containsKey('xtremeCredentials');
      if (credentialsWereProvided && result['type'] != 'XTREME_API') {
        throw ArgumentError(
          'xtremeCredentials require an Xtreme account and a JSON array',
        );
      }
      final encoded = jsonEncode(rawCredentials);
      final parsed = const XtremeCredentials().parse(encoded);
      if (parsed.length != rawCredentials.length) {
        throw ArgumentError(
          'Each Xtreme credential must have a distinct username/password pair',
        );
      }
      credentialsJson = const XtremeCredentials().toJson(parsed);
      if (credentialsWereProvided) {
        final primary = const XtremeCredentials().resolveDefault(parsed)!;
        result['username'] = primary.username;
        result['password'] = primary.password;
      }
    } else if (rawCredentials is! List) {
      throw ArgumentError('xtremeCredentials must be a JSON array');
    }
    result['xtremeCredentialsJson'] = credentialsJson;
    result['url'] = _normalizeBaseUrl(result['url'] as String);
    for (final field in _booleanFields.keys) {
      result[field] = (result[field] as bool) ? '1' : '0';
    }
    return result;
  }

  String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty || uri.path.endsWith('/')) {
      return trimmed;
    }
    return '$trimmed/';
  }

  int? _parseId(String value) {
    final trimmed = value.trim();
    if (!RegExp(r'^[1-9]\d*$').hasMatch(trimmed)) return null;
    return int.tryParse(trimmed);
  }

  static String _string(Object? value, {String fallback = ''}) =>
      value?.toString() ?? fallback;

  static String _nonBlank(Object? value, {required String fallback}) {
    final text = value?.toString() ?? '';
    return text.trim().isEmpty ? fallback : text;
  }

  static bool _boolean(Object? value, {bool defaultValue = false}) {
    if (value == null) return defaultValue;
    final normalized = value.toString().trim().toLowerCase();
    return normalized == '1' || normalized == 'true';
  }
}

class _ExpirySummary {
  const _ExpirySummary(this.date, this.state);

  final String date;
  final String state;
}
