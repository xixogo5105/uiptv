import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'm3u_account_parser.dart';
import 'account_media_context.dart';
import 'sqlite_desktop_api_account_store.dart';
import 'stalker_bulk_account_import.dart';
import 'xtreme_account_parser.dart';
import 'xtreme_credentials.dart';

/// Bounded bulk account import endpoint backed by the migrated account parsers.
class DesktopApiAccountImportShelfHandler {
  const DesktopApiAccountImportShelfHandler({required this.accounts});

  static const int _maximumBodyBytes = 8 * 1024 * 1024;
  final SqliteDesktopApiAccountStore accounts;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/accounts/import') {
      return _error(404, 'Not found');
    }
    if (request.method.toUpperCase() != 'POST') {
      return Response(
        405,
        body: jsonEncode({'error': 'Method not allowed'}),
        headers: {..._headers, 'Allow': 'POST'},
      );
    }
    final raw = await _readBody(request);
    if (raw is Response) return raw;
    dynamic json;
    try {
      json = jsonDecode(raw as String);
    } on FormatException {
      return _error(400, 'A valid JSON request body is required');
    }
    if (json is! Map) {
      return _error(400, 'A valid JSON request body is required');
    }
    final body = Map<String, Object?>.from(json);
    if (body.keys.any(
      (key) => !const {
        'sourceType',
        'data',
        'groupAccounts',
        'convertM3uToXtreme',
        'startVerificationAfterParsing',
      }.contains(key),
    )) {
      return _error(400, 'Unsupported account-import field');
    }
    final sourceType = body['sourceType'];
    final data = body['data'];
    if (sourceType is! String ||
        sourceType.trim().isEmpty ||
        data is! String ||
        data.trim().isEmpty) {
      return _error(400, 'sourceType and data are required');
    }
    for (final field in const [
      'groupAccounts',
      'convertM3uToXtreme',
      'startVerificationAfterParsing',
    ]) {
      if (body.containsKey(field) && body[field] is! bool) {
        return _error(400, 'Import options must be boolean');
      }
    }
    final group = body['groupAccounts'] as bool? ?? true;
    final convert = body['convertM3uToXtreme'] as bool? ?? true;
    final mode = sourceType.trim().toLowerCase();
    final ids = <String>[];
    try {
      if (const {'m3u', 'm3u8', 'm3u playlists'}.contains(mode)) {
        final parsed = const M3uAccountParser().parse(
          data,
          convertM3uToXtreme: convert,
          groupConvertedXtremeAccounts: group,
        );
        for (final item in parsed) {
          ids.add(
            accounts.create({
              'accountName': item.accountName,
              'type': item.type,
              'url': item.url,
              'm3u8Path': item.m3u8Path,
              'username': item.username ?? '',
              'password': item.password ?? '',
              if (item.type == 'XTREME_API')
                'xtremeCredentials': [
                  for (var index = 0; index < item.credentials.length; index++)
                    {
                      'username': item.credentials[index].username,
                      'password': item.credentials[index].password,
                      'default': index == 0,
                    },
                ],
            }),
          );
        }
      } else if (const {'stalker', 'stalker portal'}.contains(mode)) {
        final importer = const StalkerBulkAccountImporter();
        importer.saveBulkAccounts(
          data,
          groupAccounts: group,
          replaceExisting: true,
          findAccount: _findStalker,
          saveAccount: (account) => ids.add(
            accounts.create({
              'accountName': account.accountName,
              'type': 'STALKER_PORTAL',
              'url': account.url,
              'macAddressList': account.macAddressList,
              'macAddress': account.macAddressList.split(',').first.trim(),
              'serialNumber': account.serialNumber ?? '',
              'deviceId1': account.deviceId1 ?? '',
              'deviceId2': account.deviceId2 ?? '',
              'signature': account.signature ?? '',
            }),
          ),
        );
      } else if (mode == 'xtreme') {
        final parser = XtremeAccountParser(
          findAccount: _findXtreme,
          saveAccount: (account) => ids.add(_saveXtreme(account)),
        );
        parser.parseAndSave(data, groupAccounts: group, replaceExisting: true);
      } else {
        return _error(400, 'Unsupported account source type');
      }
    } on ArgumentError catch (error) {
      return _error(400, error.message?.toString() ?? 'Invalid account data');
    } on Object {
      return _error(422, 'Unable to parse or save the supplied accounts');
    }
    if (ids.isEmpty) {
      return _error(422, 'No accounts could be parsed and saved');
    }
    final items = [
      for (final summary in accounts.summaries())
        if (ids.contains('${summary['dbId']}')) summary,
    ];
    final startVerification =
        body['startVerificationAfterParsing'] as bool? ?? true;
    return Response(
      201,
      body: jsonEncode({
        'items': items,
        'count': items.length,
        'verificationAccountIds': startVerification ? ids : <String>[],
      }),
      headers: _headers,
    );
  }

  Future<dynamic> _readBody(Request request) async {
    try {
      final bytes = await request.read().fold<List<int>>(<int>[], (all, chunk) {
        if (all.length + chunk.length > _maximumBodyBytes) {
          throw const _TooLarge();
        }
        return all..addAll(chunk);
      });
      return utf8.decode(bytes);
    } on _TooLarge {
      return _error(413, 'Request body is too large');
    } on FormatException {
      return _error(400, 'A valid JSON request body is required');
    }
  }

  ImportedStalkerAccount? _findStalker(String name) {
    final row = _summary(name);
    if (row == null) return null;
    final details = accounts.details('${row['dbId']}')!;
    return ImportedStalkerAccount(
      accountName: name,
      url: '${details['url'] ?? ''}',
      macAddressList:
          '${details['macAddressList'] ?? details['macAddress'] ?? ''}',
      serialNumber: details['serialNumber'] as String?,
      deviceId1: details['deviceId1'] as String?,
      deviceId2: details['deviceId2'] as String?,
      signature: details['signature'] as String?,
    );
  }

  Account? _findXtreme(String name) {
    final row = _summary(name);
    if (row == null) return null;
    final details = accounts.details('${row['dbId']}')!;
    return Account(
      accountName: name,
      dbId: '${row['dbId']}',
      token: null,
      portalUrl: '${details['url'] ?? ''}',
      action: AccountAction.itv,
      cacheEnabled: details['cacheEnabled'] as bool? ?? true,
      providerSettings: {
        'type': 'XTREME_API',
        'username': details['username'] ?? '',
        'password': details['password'] ?? '',
        'xtremeCredentialsJson': jsonEncode(details['xtremeCredentials'] ?? []),
      },
    );
  }

  String _saveXtreme(Account account) {
    final provider = account.providerSettings;
    final parsedCredentials = const XtremeCredentials().parse(
      '${provider['xtremeCredentialsJson'] ?? ''}',
    );
    return accounts.create({
      'accountName': account.accountName,
      'type': 'XTREME_API',
      'url': account.portalUrl,
      'username': provider['username'] ?? '',
      'password': provider['password'] ?? '',
      'xtremeCredentials': [
        for (final credential in parsedCredentials)
          {
            'username': credential.username,
            'password': credential.password,
            'default': credential.isDefault,
          },
      ],
    });
  }

  Map<String, Object?>? _summary(String name) {
    for (final row in accounts.summaries()) {
      if (row['accountName'] == name) return row;
    }
    return null;
  }

  Response _error(int status, String message) =>
      Response(status, body: jsonEncode({'error': message}), headers: _headers);

  static const _headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  };
}

class _TooLarge implements Exception {
  const _TooLarge();
}
