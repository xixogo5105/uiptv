import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_api_account_store.dart';
import 'sqlite_desktop_api_catalog_store.dart';

typedef ProviderCategoriesLoader = Future<List<Map<String, Object?>>?> Function({
  required String accountId,
  required String mode,
  String search,
});
typedef ProviderChannelsLoader = Future<Map<String, Object?>?> Function({
  required String accountId,
  required String categoryId,
  required String mode,
  required int page,
  required int pageSize,
  required int apiOffset,
});

/// Serves the Desktop API catalogue operations from persisted Dart services.
///
/// Requests that need a provider network call are reported as unavailable;
/// they are never answered with a fabricated empty catalogue.
class DesktopApiCatalogShelfHandler {
  const DesktopApiCatalogShelfHandler({
    required this.accounts,
    required this.catalog,
    this.loadProviderCategories,
    this.loadProviderChannels,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteDesktopApiAccountStore accounts;
  final SqliteDesktopApiCatalogStore catalog;
  final ProviderCategoriesLoader? loadProviderCategories;
  final ProviderChannelsLoader? loadProviderChannels;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    if (path == '/api/v1/categories') return _categories(request);
    if (path == '/api/v1/channels') return _channels(request);
    if (path == '/api/v1/categories/remove') return _removeCategories(request);
    return _json(HttpStatus.notFound, {
      'error': 'Unknown desktop API endpoint',
    });
  }

  Future<Response> _categories(Request request) async {
    if (request.method.toUpperCase() != 'GET') {
      return _methodNotAllowed('GET');
    }
    final query = request.requestedUri.queryParameters;
    final accountId = query['accountId']?.trim() ?? '';
    final mode = _mode(query['mode']);
    if (accountId.isEmpty || mode == null) {
      return _json(HttpStatus.badRequest, {
        'error': 'accountId and a valid mode are required',
      });
    }
    if (accounts.details(accountId) == null) {
      return _json(HttpStatus.notFound, {'error': 'Account not found'});
    }
    try {
      final result = catalog.categories(
        accountId: accountId,
        mode: mode,
        search: query['search'] ?? '',
      );
      if (result == null) {
        final loader = loadProviderCategories;
        if (loader != null) {
          final fetched = await loader(
            accountId: accountId,
            mode: mode,
            search: query['search'] ?? '',
          );
          if (fetched == null) return _providerUnavailable('categories');
          return _json(HttpStatus.ok, fetched);
        }
        return _providerUnavailable('categories');
      }
      return _json(HttpStatus.ok, result);
    } on ArgumentError catch (error) {
      return _json(HttpStatus.badRequest, {
        'error': error.message?.toString() ?? 'Invalid category request',
      });
    }
  }

  Future<Response> _channels(Request request) async {
    if (request.method.toUpperCase() != 'GET') {
      return _methodNotAllowed('GET');
    }
    final query = request.requestedUri.queryParameters;
    final accountId = query['accountId']?.trim() ?? '';
    final categoryId = query['categoryId']?.trim() ?? '';
    final mode = _mode(query['mode']);
    final page = _positiveInt(query['page'], 1);
    final pageSize = _positiveInt(query['pageSize'], 100);
    final apiOffset = _nonNegativeInt(query['apiOffset'], 0);
    if (accountId.isEmpty ||
        categoryId.isEmpty ||
        mode == null ||
        page == null ||
        pageSize == null ||
        pageSize > 200 ||
        apiOffset == null) {
      return _json(HttpStatus.badRequest, {
        'error': 'accountId, categoryId, valid mode, and bounded pagination are required',
      });
    }
    if (accounts.details(accountId) == null) {
      return _json(HttpStatus.notFound, {'error': 'Account not found'});
    }
    try {
      final result = catalog.cachedLiveChannels(
        accountId: accountId,
        categoryDatabaseId: categoryId,
        mode: mode,
        page: page,
        pageSize: pageSize,
      );
      if (result == null) {
        final loader = loadProviderChannels;
        if (loader != null) {
          final fetched = await loader(
            accountId: accountId,
            categoryId: categoryId,
            mode: mode,
            page: page,
            pageSize: pageSize,
            apiOffset: apiOffset,
          );
          if (fetched != null) return _json(HttpStatus.ok, fetched);
        }
        return _providerUnavailable('channels');
      }
      return _json(HttpStatus.ok, {
        'items': result['items'],
        'nextPage': result['nextPage'],
        'hasMore': result['hasMore'],
        'apiOffset': apiOffset == 0 ? result['apiOffset'] : apiOffset,
      });
    } on ArgumentError catch (error) {
      return _json(HttpStatus.badRequest, {
        'error': error.message?.toString() ?? 'Invalid channel request',
      });
    }
  }

  Future<Response> _removeCategories(Request request) async {
    if (request.method.toUpperCase() != 'POST') {
      return _methodNotAllowed('POST');
    }
    final body = await _readObject(request);
    if (body.response != null) return body.response!;
    final value = body.value!;
    if (!const {'accountId', 'mode', 'categoryIds'}.containsAll(value.keys)) {
      return _json(HttpStatus.badRequest, {
        'error': 'Unsupported category removal field',
      });
    }
    final accountId = value['accountId'] is String
        ? (value['accountId']! as String).trim()
        : '';
    final mode = _mode(value['mode'] as String? ?? 'itv');
    final idsValue = value['categoryIds'];
    if (accountId.isEmpty || idsValue is! List || idsValue.isEmpty) {
      return _json(HttpStatus.badRequest, {
        'error': 'accountId and at least one category ID are required',
      });
    }
    if (mode == null ||
        idsValue.any((id) => id is! String || id.trim().isEmpty)) {
      return _json(HttpStatus.badRequest, {
        'error': 'Category IDs must be non-empty strings',
      });
    }
    if (idsValue.any((id) => (id as String).trim().toLowerCase() == 'all')) {
      return _json(HttpStatus.badRequest, {
        'error': 'The All category cannot be removed',
      });
    }
    if (accounts.details(accountId) == null) {
      return _json(HttpStatus.notFound, {'error': 'Account not found'});
    }
    try {
      final result = catalog.removeCachedCategories(
        accountId: accountId,
        mode: mode,
        categoryIds: [for (final id in idsValue) id as String],
      );
      return _json(HttpStatus.ok, result ?? {'error': 'Account not found'});
    } on ArgumentError catch (error) {
      return _json(HttpStatus.badRequest, {
        'error':
            error.message?.toString() ?? 'Invalid category removal request',
      });
    }
  }

  Future<({Map<String, Object?>? value, Response? response})> _readObject(
    Request request,
  ) async {
    final declaredLength = int.tryParse(
      request.headers[HttpHeaders.contentLengthHeader] ?? '',
    );
    if (declaredLength != null && declaredLength > maxRequestBodyBytes) {
      return (
        value: null,
        response: _json(HttpStatus.requestEntityTooLarge, {
          'error': 'Request body is too large',
        }),
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (bytes.length + chunk.length > maxRequestBodyBytes) {
        return (
          value: null,
          response: _json(HttpStatus.requestEntityTooLarge, {
            'error': 'Request body is too large',
          }),
        );
      }
      bytes.add(chunk);
    }
    try {
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (decoded is! Map) throw const FormatException();
      return (value: Map<String, Object?>.from(decoded), response: null);
    } on FormatException {
      return (
        value: null,
        response: _json(HttpStatus.badRequest, {
          'error': 'A valid JSON request body is required',
        }),
      );
    } on TypeError {
      return (
        value: null,
        response: _json(HttpStatus.badRequest, {
          'error': 'A valid JSON request body is required',
        }),
      );
    }
  }

  String? _mode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'itv';
    final normalized = raw.trim().toLowerCase();
    return const {'itv', 'vod', 'series'}.contains(normalized)
        ? normalized
        : null;
  }

  int? _positiveInt(String? raw, int defaultValue) {
    if (raw == null || raw.trim().isEmpty) return defaultValue;
    final value = int.tryParse(raw);
    return value != null && value > 0 ? value : null;
  }

  int? _nonNegativeInt(String? raw, int defaultValue) {
    if (raw == null || raw.trim().isEmpty) return defaultValue;
    final value = int.tryParse(raw);
    return value != null && value >= 0 ? value : null;
  }

  Response _providerUnavailable(String operation) => Response(
    HttpStatus.notImplemented,
    body: jsonEncode({'error': 'Live provider $operation are not connected'}),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );

  Response _methodNotAllowed(String allow) => _json(
    HttpStatus.methodNotAllowed,
    {'error': 'Method not allowed'},
  ).change(headers: {'Allow': allow});

  Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}
