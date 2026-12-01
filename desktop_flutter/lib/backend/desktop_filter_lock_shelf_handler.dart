import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'filter_lock_service.dart';
import 'sqlite_filter_lock_store.dart';

/// Shelf implementation of the Java filter-lock and protected-filter routes.
class DesktopFilterLockShelfHandler {
  DesktopFilterLockShelfHandler({
    required this.store,
    FilterLockService? service,
  }) : service = service ?? const FilterLockService();

  static const int _maximumBodyBytes = 8 * 1024 * 1024;
  final SqliteFilterLockStore store;
  final FilterLockService service;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    final filters = path == '/api/v1/filter-lock/filters';
    if (!filters && path != '/api/v1/filter-lock') {
      return _error(HttpStatus.notFound, 'notFound', 'Not found');
    }
    final method = request.method.toUpperCase();
    if (filters && method != 'GET' && method != 'PUT') {
      return Response(
        HttpStatus.methodNotAllowed,
        headers: {'Allow': 'GET, PUT', ..._headers},
      );
    }
    if (!filters && method != 'GET' && method != 'POST') {
      return Response(
        HttpStatus.methodNotAllowed,
        headers: {'Allow': 'GET, POST', ..._headers},
      );
    }
    final persisted = store.read();
    final rawHash = persisted['filterLockHash'];
    final hash = rawHash == null ? null : '$rawHash';
    service.synchronizeHash(hash);
    if (filters) return _filters(request, method, persisted);
    if (method == 'GET') return _json(_status());
    final body = await _readBody(request);
    if (body is Response) return body;
    final decoded = _decodeObject(body);
    if (decoded is Response) return decoded;
    final passwordValidation = _validateFields(
      decoded,
      const {'action', 'currentPassword', 'newPassword'},
      const {'action', 'currentPassword', 'newPassword'},
      1024,
    );
    if (passwordValidation != null) {
      return _error(400, passwordValidation, _message(passwordValidation));
    }
    final action = decoded['action'] as String? ?? '';
    final configuration = FilterLockConfiguration(filterLockHash: hash);
    try {
      switch (action) {
        case 'unlock':
          if (!service.unlockWithPassword(
            decoded['currentPassword'] as String? ?? '',
          )) {
            return _error(
              401,
              'filterLockCurrentPasswordInvalid',
              'Current password is incorrect',
            );
          }
        case 'lock':
          service.clearUnlockSession();
        case 'setPassword':
          if (service.hasPasswordConfigured) {
            return _plainError(409, 'Password is already configured');
          }
          service.applyInitialPassword(
            configuration,
            decoded['newPassword'] as String? ?? '',
          );
          store.saveHash(configuration.filterLockHash!);
        case 'changePassword':
          service.applyPasswordChange(
            configuration,
            decoded['currentPassword'] as String? ?? '',
            decoded['newPassword'] as String? ?? '',
          );
          store.saveHash(configuration.filterLockHash!);
        case 'clearPassword':
          service.clearPassword(
            configuration,
            decoded['currentPassword'] as String? ?? '',
          );
          store.saveHash('');
        default:
          return _plainError(400, 'Unsupported filter-lock action');
      }
    } on ArgumentError catch (error) {
      final key = error.message.toString();
      final status = key == 'filterLockCurrentPasswordInvalid' ? 401 : 400;
      return _error(status, key, _message(key));
    }
    return _json(_status());
  }

  Future<Response> _filters(
    Request request,
    String method,
    Map<String, Object?> persisted,
  ) async {
    if (!service.isUnlocked) {
      return _error(
        423,
        'filterLockHiddenCategoriesPrompt',
        'Unlock parental controls to view or update filters',
      );
    }
    if (method == 'PUT') {
      final body = await _readBody(request);
      if (body is Response) return body;
      final decoded = _decodeObject(body);
      if (decoded is Response) return decoded;
      final validation = _validateFields(
        decoded,
        const {
          'filterCategoriesList',
          'filterChannelsList',
          'restrictionsActive',
        },
        const {'filterCategoriesList', 'filterChannelsList'},
        65536,
      );
      if (validation != null) return _plainError(400, validation);
      if (decoded.containsKey('restrictionsActive') &&
          decoded['restrictionsActive'] is! bool) {
        return _plainError(400, 'restrictionsActive must be a boolean');
      }
      final categories = decoded.containsKey('filterCategoriesList')
          ? decoded['filterCategoriesList'] as String
          : '${persisted['filterCategoriesList'] ?? ''}';
      final channels = decoded.containsKey('filterChannelsList')
          ? decoded['filterChannelsList'] as String
          : '${persisted['filterChannelsList'] ?? ''}';
      final pauseFiltering = decoded.containsKey('restrictionsActive')
          ? !(decoded['restrictionsActive'] as bool)
          : _asBool(persisted['pauseFiltering']);
      store.saveFilters(
        categories: categories,
        channels: channels,
        pauseFiltering: pauseFiltering,
      );
      persisted = store.read();
    }
    final pauseFiltering = _asBool(persisted['pauseFiltering']);
    return _json({
      'filterCategoriesList': '${persisted['filterCategoriesList'] ?? ''}',
      'filterChannelsList': '${persisted['filterChannelsList'] ?? ''}',
      'restrictionsActive': !pauseFiltering,
    });
  }

  String? _validateFields(
    Map<String, Object?> values,
    Set<String> allowed,
    Set<String> stringFields,
    int maxStringLength,
  ) {
    for (final entry in values.entries) {
      if (!allowed.contains(entry.key)) {
        return 'Unsupported request field: ${entry.key}';
      }
      if (stringFields.contains(entry.key)) {
        if (entry.value is! String) return '${entry.key} must be a string';
        if ((entry.value as String).length > maxStringLength) {
          return '${entry.key} is too long';
        }
      }
    }
    return null;
  }

  Map<String, Object?> _status() => {
    'passwordConfigured': service.hasPasswordConfigured,
    'unlocked': service.isUnlocked,
    'unlockWindowMinutes': 10,
    'minimumPasswordLength': 6,
  };

  Future<dynamic> _readBody(Request request) async {
    try {
      final bytes = await request.read().fold<List<int>>(<int>[], (all, chunk) {
        if (all.length + chunk.length > _maximumBodyBytes) {
          throw const _BodyTooLarge();
        }
        return all..addAll(chunk);
      });
      return utf8.decode(bytes, allowMalformed: false);
    } on _BodyTooLarge {
      return _plainError(413, 'Request body is too large');
    } on FormatException {
      return _plainError(400, 'A valid JSON request body is required');
    }
  }

  dynamic _decodeObject(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is Map) return Map<String, Object?>.from(value);
      return _plainError(400, 'A valid JSON request body is required');
    } on FormatException {
      return _plainError(400, 'A valid JSON request body is required');
    } on TypeError {
      return _plainError(400, 'A valid JSON request body is required');
    }
  }

  bool _asBool(Object? value) =>
      value == true ||
      const {'1', 'true', 'yes', 'on'}.contains('$value'.toLowerCase());

  String _message(String key) => switch (key) {
    'filterLockPasswordTooShort' =>
      'Password must contain at least 6 characters',
    'filterLockPasswordNotSet' => 'Password is not configured',
    'filterLockCurrentPasswordInvalid' => 'Current password is incorrect',
    _ => key,
  };

  static const _headers = {
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json; charset=utf-8',
  };

  Response _json(Map<String, Object?> value) =>
      Response.ok(jsonEncode(value), headers: _headers);

  Response _plainError(int status, String message) =>
      Response(status, body: jsonEncode({'error': message}), headers: _headers);

  Response _error(int status, String key, String message) => Response(
    status,
    body: jsonEncode({'error': message, 'errorKey': key}),
    headers: _headers,
  );
}

class _BodyTooLarge implements Exception {
  const _BodyTooLarge();
}
