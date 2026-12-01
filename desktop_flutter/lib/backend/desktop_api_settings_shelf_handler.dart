import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_api_settings_store.dart';

/// Shelf adapter for Java's `/api/v1/settings` GET and PUT contract.
class DesktopApiSettingsShelfHandler {
  const DesktopApiSettingsShelfHandler({
    required this.settings,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteDesktopApiSettingsStore settings;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/settings') {
      return Response.notFound('');
    }
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _json(HttpStatus.ok, settings.read());
      case 'PUT':
        final body = await _readBody(request);
        if (body.response != null) return body.response!;
        final status = settings.save(body.value!);
        if (status != HttpStatus.ok) {
          return _json(HttpStatus.badRequest, {
            'error': 'Invalid settings request',
          });
        }
        return _json(HttpStatus.ok, settings.read(restartRequired: true));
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
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxRequestBodyBytes) {
        return (
          value: null,
          response: _json(HttpStatus.requestEntityTooLarge, {
            'error': 'Request body is too large',
          }),
        );
      }
      builder.add(chunk);
    }
    try {
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is! Map) throw const FormatException();
      return (value: Map<String, Object?>.from(decoded), response: null);
    } on FormatException {
      return (
        value: null,
        response: _json(HttpStatus.badRequest, {
          'error': 'Invalid settings request',
        }),
      );
    } on TypeError {
      return (
        value: null,
        response: _json(HttpStatus.badRequest, {
          'error': 'Invalid settings request',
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
