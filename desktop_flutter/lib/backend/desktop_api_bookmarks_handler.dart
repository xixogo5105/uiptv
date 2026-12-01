import 'dart:convert';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_bookmark_store.dart';

class DesktopApiBookmarksHandler {
  const DesktopApiBookmarksHandler({required this.bookmarks});

  static const int maxRequestBodyBytes = 8 * 1024 * 1024;

  final SqliteDesktopBookmarkStore bookmarks;

  Future<Response> call(Request request) async {
    final method = request.method.toUpperCase();
    if (method == 'GET') return _list(request);
    if (method == 'POST') return _create(request);
    if (method == 'PATCH') return _move(request);
    if (method == 'DELETE') return _delete(request);
    return Response(405, headers: const {'Allow': 'GET,POST,PATCH,DELETE'});
  }

  Response _list(Request request) {
    final query = request.requestedUri.queryParameters;
    final offset = _nonNegativeInt(query['offset'], 0);
    final limit = _positiveInt(query['limit'], 100);
    if (offset == null || limit == null || limit > 200) {
      return _json(400, {
        'error': 'offset must be non-negative and limit must be 1-200',
      });
    }
    final rows = bookmarks.page(
      offset: offset,
      limit: limit,
      categoryId: query['categoryId'],
    );
    final hasMore = rows.length > limit;
    return _json(200, {
      'items': rows.take(limit).toList(growable: false),
      'offset': offset,
      'limit': limit,
      'hasMore': hasMore,
    });
  }

  Future<Response> _create(Request request) async {
    final parsed = await _readJson(request);
    if (parsed.response != null) return parsed.response!;
    final body = parsed.value!;
    final accountId = _string(body['accountId']);
    final categoryId = _string(body['categoryId']);
    final channelId = _string(body['channelId']);
    final bookmarkCategoryId = _string(body['bookmarkCategoryId']);
    if (accountId.isEmpty || categoryId.isEmpty || channelId.isEmpty) {
      return _json(400, {
        'error': 'accountId, categoryId, and channelId are required',
      });
    }
    final saved = bookmarks.addCachedLiveChannel(
      accountId: accountId,
      categoryDbId: categoryId,
      channelDbId: channelId,
      bookmarkCategoryId: bookmarkCategoryId,
    );
    if (saved == null) {
      return _json(404, {
        'error': 'Cached live channel not found for this account and category',
      });
    }
    return _json(200, {
      'status': saved['action'],
      'bookmarkId': saved['bookmarkId'],
    });
  }

  Future<Response> _move(Request request) async {
    final parsed = await _readJson(request);
    if (parsed.response != null) return parsed.response!;
    final body = parsed.value!;
    final bookmarkId = _string(body['bookmarkId']);
    if (bookmarkId.isEmpty || !body.containsKey('categoryId')) {
      return _json(400, {'error': 'bookmarkId and categoryId are required'});
    }
    if (!bookmarks.moveToCategory(bookmarkId, _string(body['categoryId']))) {
      return _json(404, {'error': 'Bookmark or category not found'});
    }
    return _json(200, {'status': 'ok'});
  }

  Response _delete(Request request) {
    final bookmarkId = request.requestedUri.queryParameters['bookmarkId'];
    if (bookmarkId == null || bookmarkId.trim().isEmpty) {
      return _json(400, {'error': 'bookmarkId is required'});
    }
    if (!bookmarks.delete(bookmarkId)) {
      return _json(404, {'error': 'Favourite not found'});
    }
    return _json(200, {'status': 'ok'});
  }

  Future<_ParsedObject> _readJson(Request request) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (bytes.length + chunk.length > maxRequestBodyBytes) {
        return _ParsedObject(
          response: _json(413, {'error': 'Request body is too large'}),
        );
      }
      bytes.add(chunk);
    }
    try {
      final value = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (value is Map) {
        return _ParsedObject(value: Map<String, Object?>.from(value));
      }
    } on FormatException {
      return _ParsedObject(
        response: _json(400, {
          'error': 'A valid JSON request body is required',
        }),
      );
    } on TypeError {
      // Non-object JSON is reported as an invalid JSON request body below.
    }
    return _ParsedObject(
      response: _json(400, {'error': 'A valid JSON request body is required'}),
    );
  }

  int? _nonNegativeInt(String? value, int fallback) {
    if (value == null) return fallback;
    final parsed = int.tryParse(value);
    return parsed != null && parsed >= 0 ? parsed : null;
  }

  int? _positiveInt(String? value, int fallback) {
    if (value == null) return fallback;
    final parsed = int.tryParse(value);
    return parsed != null && parsed > 0 ? parsed : null;
  }

  String _string(Object? value) => value?.toString().trim() ?? '';

  Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}

class _ParsedObject {
  const _ParsedObject({this.value, this.response});

  final Map<String, Object?>? value;
  final Response? response;
}
