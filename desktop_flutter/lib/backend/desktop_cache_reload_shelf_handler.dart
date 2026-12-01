import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'desktop_cache_reload_job_manager.dart';
import 'desktop_api_gateway_policy.dart';
import 'sqlite_desktop_api_account_store.dart';

/// HTTP adapter for the desktop cache reload job manager.
///
/// Production M3U and provider reload services are surfaced through the same
/// asynchronous job contract.
class DesktopCacheReloadShelfHandler {
  const DesktopCacheReloadShelfHandler({
    required this.accounts,
    required this.jobs,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteDesktopApiAccountStore accounts;
  final DesktopCacheReloadJobManager jobs;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    if (path == '/api/v1/cache-reloads/accounts') {
      if (request.method.toUpperCase() != 'GET') return _method('GET');
      return _json(200, [
        for (final item in accounts.summaries())
          if (_supportsReload('${item['type'] ?? ''}'))
            {
              'dbId': item['dbId'],
              'accountName': item['accountName'],
              'type': item['type'],
              'pinToTop': item['pinToTop'],
              'cacheEnabled': item['cacheEnabled'],
              'webPlaybackProxy': item['webPlaybackProxy'],
              'expiryDate': item['expiryDate'] ?? '',
              'expiryState': item['expiryState'] ?? 'unknown',
              'accountStatus': item['accountStatus'] ?? '',
            },
      ]);
    }
    if (path == '/api/v1/cache-reloads') {
      if (request.method.toUpperCase() != 'POST') return _method('POST');
      final body = await _readObject(request);
      if (body.response != null) return body.response!;
      final value = body.value!;
      for (final key in value.keys) {
        if (!const {'accountIds', 'failurePolicy'}.contains(key)) {
          return _json(400, {'error': 'Unsupported request field: $key'});
        }
      }
      final idsValue = value['accountIds'];
      if (idsValue is! List) {
        return _json(400, {'error': 'accountIds must be an array'});
      }
      if (idsValue.any((id) => id is! String)) {
        return _json(400, {'error': 'accountIds must contain strings'});
      }
      final ids = idsValue.cast<String>().toSet().toList();
      if (ids.isEmpty)
        return _json(400, {'error': 'At least one account is required'});
      if (ids.length > 200)
        return _json(400, {'error': 'Too many accounts selected'});
      final selected = <ReloadAccount>[];
      for (final id in ids) {
        if (id.trim().isEmpty)
          return _json(400, {'error': 'Account IDs must not be blank'});
        final details = accounts.details(id);
        if (details == null)
          return _json(400, {'error': 'An account no longer exists'});
        final type = '${details['type'] ?? ''}';
        final summary = accounts.summaries().firstWhere(
          (row) => '${row['dbId']}' == id,
          orElse: () => const <String, Object?>{},
        );
        if (!_supportsReload(type)) {
          return _json(400, {
            'error': 'An account type does not support cache reload',
          });
        }
        selected.add(
          ReloadAccount(
            dbId: id,
            accountName: '${details['accountName'] ?? ''}',
            url: const {'M3U8_LOCAL', 'M3U8_URL'}.contains(type)
                ? '${details['m3u8Path'] ?? ''}'
                : '${details['url'] ?? ''}',
            type: type,
            accountInfo: {
              'expiryDate': summary['expiryDate'] ?? '',
              'expiryState': summary['expiryState'] ?? 'unknown',
              'accountStatus': summary['accountStatus'] ?? '',
            },
            cacheEnabled: details['cacheEnabled'] as bool? ?? true,
            canIgnoreDomain: _canIgnoreDomain(type, details),
          ),
        );
      }
      final policy = value['failurePolicy'] ?? 'ask';
      if (policy is! String)
        return _json(400, {'error': 'Unsupported failure policy'});
      try {
        return _json(202, _jobJson(jobs.start(selected, policy)));
      } on ArgumentError catch (error) {
        return _json(400, {
          'error': error.message?.toString() ?? 'Invalid reload request',
        });
      } on StateError catch (error) {
        return _json(409, {'error': error.message});
      }
    }
    final match = RegExp(
      r'^/api/v1/cache-reloads/([^/]+)(?:/(stop|decision))?$',
    ).firstMatch(path);
    if (match == null) return _json(404, {'error': 'Unknown cache reload job'});
    final jobId = Uri.decodeComponent(match.group(1)!);
    final action = match.group(2);
    if (action == null && request.method.toUpperCase() == 'GET') {
      final snapshot = jobs.get(jobId);
      return snapshot == null
          ? _json(404, {'error': 'Cache reload job not found'})
          : _json(200, _jobJson(snapshot));
    }
    if (action == 'stop' && request.method.toUpperCase() == 'POST') {
      if (!jobs.stop(jobId))
        return _json(409, {'error': 'Cache reload job is not running'});
      return _json(200, _jobJson(jobs.get(jobId)!));
    }
    if (action == 'decision' && request.method.toUpperCase() == 'POST') {
      final body = await _readObject(request);
      if (body.response != null) return body.response!;
      for (final key in body.value!.keys) {
        if (key != 'decision') {
          return _json(400, {'error': 'Unsupported request field: $key'});
        }
      }
      final decision = body.value!['decision'];
      if (decision is! String)
        return _json(400, {'error': 'Unsupported failure decision'});
      try {
        if (!jobs.decide(jobId, decision)) {
          return _json(409, {'error': 'No failure decision is pending'});
        }
        return _json(200, _jobJson(jobs.get(jobId)!));
      } on ArgumentError catch (error) {
        return _json(400, {
          'error': error.message?.toString() ?? 'Invalid failure decision',
        });
      }
    }
    return Response(405, headers: {..._headers, 'Allow': 'GET,POST'});
  }

  Map<String, Object?> _jobJson(ReloadJobSnapshot snapshot) => {
    'jobId': snapshot.jobId,
    'status': snapshot.status,
    'total': snapshot.accounts.length,
    'completed': snapshot.completed,
    'failurePolicy': snapshot.failurePolicy,
    'stopRequested': snapshot.stopRequested,
    'accounts': [
      for (final item in snapshot.accounts)
        {
          'dbId': item.dbId,
          'accountName': item.accountName,
          'type': item.type,
          'accountInfo': item.accountInfo,
          'status': item.status,
          'channelCount': item.channelCount,
          'fetchedChannelCount': item.fetchedChannelCount,
          'censoredCategories': item.censoredCategories,
          'censoredChannels': item.censoredChannels,
          'reasons': [
            for (final reason in item.reasons)
              const DesktopApiGatewayPolicy().redactLog(reason),
          ],
          'logs': [
            for (final line in item.logs)
              const DesktopApiGatewayPolicy().redactLog(line),
          ],
        },
    ],
    'logs': [
      for (final line in snapshot.logs)
        const DesktopApiGatewayPolicy().redactLog(line),
    ],
    'finishedAt': snapshot.finishedAt,
    if (snapshot.pendingFailure case final pending?)
      'pendingFailure': {
        'accountDbId': pending.accountDbId,
        'accountName': pending.accountName,
        'reason': const DesktopApiGatewayPolicy().redactLog(pending.reason),
        'canIgnoreDomain': pending.canIgnoreDomain,
      },
  };

  bool _supportsReload(String type) =>
      type == 'M3U8_LOCAL' ||
      type == 'M3U8_URL' ||
      type == 'XTREME_API' ||
      type == 'STALKER_PORTAL';

  bool _canIgnoreDomain(String type, Map<String, Object?> details) {
    if (type == 'M3U8_LOCAL' || type == 'M3U8_URL') return true;
    if (type == 'XTREME_API') {
      final credentials = details['xtremeCredentials'];
      return credentials is! List || credentials.length <= 1;
    }
    if (type == 'STALKER_PORTAL') {
      final list = '${details['macAddressList'] ?? ''}'.trim();
      final raw = list.isEmpty ? '${details['macAddress'] ?? ''}' : list;
      return raw
              .split(',')
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .take(2)
              .length <=
          1;
    }
    return false;
  }

  Future<({Map<String, Object?>? value, Response? response})> _readObject(
    Request request,
  ) async {
    final length = int.tryParse(
      request.headers[HttpHeaders.contentLengthHeader] ?? '',
    );
    if (length != null && length > maxRequestBodyBytes) {
      return (
        value: null,
        response: _json(413, {'error': 'Request body is too large'}),
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (bytes.length + chunk.length > maxRequestBodyBytes) {
        return (
          value: null,
          response: _json(413, {'error': 'Request body is too large'}),
        );
      }
      bytes.add(chunk);
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      return (
        value: null,
        response: _json(400, {
          'error': 'A valid JSON request body is required',
        }),
      );
    }
    if (decoded is! Map) {
      return (
        value: null,
        response: _json(400, {
          'error': 'A valid JSON request body is required',
        }),
      );
    }
    return (value: Map<String, Object?>.from(decoded), response: null);
  }

  Response _method(String allow) =>
      Response(405, headers: {..._headers, 'Allow': allow});

  Response _json(int status, Object body) =>
      Response(status, body: jsonEncode(body), headers: _headers);

  static const _headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  };
}
