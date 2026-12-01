import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_publication_store.dart';

/// Shelf adapter for the Java Desktop publication settings endpoint.
class DesktopApiPublicationShelfHandler {
  const DesktopApiPublicationShelfHandler({
    required this.publication,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteDesktopPublicationStore publication;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/publication') {
      return Response.notFound('');
    }
    switch (request.method.toUpperCase()) {
      case 'GET':
        final accountId = request.requestedUri.queryParameters['accountId'];
        if (accountId != null) {
          final playlist = publication.playlist(accountId);
          if (playlist == null) {
            return _json(HttpStatus.notFound, {
              'error': 'Publication playlist unavailable',
            });
          }
          return _json(HttpStatus.ok, playlist);
        }
        return _json(HttpStatus.ok, publication.read());
      case 'PUT':
        final body = await _readBody(request);
        if (body.response != null) return body.response!;
        final status = publication.save(body.value!);
        if (status != HttpStatus.ok) {
          return _json(HttpStatus.badRequest, {
            'error': 'Invalid publication selections',
          });
        }
        return _json(HttpStatus.ok, {'status': 'ok'});
      default:
        return _json(HttpStatus.methodNotAllowed, {
          'error': 'Method not allowed',
        }).change(headers: const {'Allow': 'GET,PUT'});
    }
  }

  Future<({Map<String, Object?>? value, Response? response})> _readBody(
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
          'error': 'Invalid publication selections',
        }),
      );
    } on TypeError {
      return (
        value: null,
        response: _json(HttpStatus.badRequest, {
          'error': 'Invalid publication selections',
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
