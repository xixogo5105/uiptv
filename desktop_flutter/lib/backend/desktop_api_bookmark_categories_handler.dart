import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_bookmark_category_store.dart';

/// SQLite-backed implementation of Java's `/api/v1/bookmark-categories` API.
class DesktopApiBookmarkCategoriesHandler {
  const DesktopApiBookmarkCategoriesHandler({
    required this.categories,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteBookmarkCategoryStore categories;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _json(HttpStatus.ok, categories.list());
      case 'POST':
        final body = await _readBody(request);
        if (body.response != null) return body.response!;
        final name = body.value?['name'];
        final normalized = name is String ? name.trim() : '';
        if (normalized.isEmpty) {
          return _json(HttpStatus.badRequest, {'error': 'name is required'});
        }
        categories.add(normalized);
        return _json(HttpStatus.created, {'status': 'created'});
      case 'DELETE':
        final categoryId = request.requestedUri.queryParameters['categoryId']
                ?.trim() ??
            '';
        if (int.tryParse(categoryId) == null ||
            int.parse(categoryId) <= 0) {
          return _json(HttpStatus.badRequest, {
            'error': 'categoryId is required',
          });
        }
        if (!categories.remove(categoryId)) {
          return _json(HttpStatus.notFound, {
            'error': 'Bookmark category not found',
          });
        }
        return _json(HttpStatus.ok, {'status': 'deleted'});
      default:
        return _json(HttpStatus.methodNotAllowed, {
          'error': 'Method not allowed',
        }).change(headers: const {'Allow': 'GET,POST,DELETE'});
    }
  }

  Future<({Map<String, Object?>? value, Response? response})> _readBody(
    Request request,
  ) async {
    final length = int.tryParse(
      request.headers[HttpHeaders.contentLengthHeader] ?? '',
    );
    if (length != null && length > maxRequestBodyBytes) {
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

  Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}
