import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'account_config_http.dart';

/// Shelf adapter for Java's legacy `/config` and versioned config routes.
class ConfigJsonShelfHandler {
  const ConfigJsonShelfHandler(
    this.delegate, {
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final ConfigJsonHttpHandler delegate;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    if (path != '/config' && path != '/api/v1/config') {
      return Response.notFound('');
    }
    String? body;
    if (const {'POST', 'PUT'}.contains(request.method.toUpperCase())) {
      final length = int.tryParse(
        request.headers[HttpHeaders.contentLengthHeader] ?? '',
      );
      if (length != null && length > maxRequestBodyBytes) {
        return _tooLarge();
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in request.read()) {
        if (bytes.length + chunk.length > maxRequestBodyBytes) {
          return _tooLarge();
        }
        bytes.add(chunk);
      }
      body = utf8.decode(bytes.takeBytes(), allowMalformed: true);
    }
    final result = delegate.handle(method: request.method, body: body);
    return Response(
      result.statusCode,
      body: result.body,
      headers: result.headers,
    );
  }

  Response _tooLarge() => Response(
    HttpStatus.requestEntityTooLarge,
    body: jsonEncode({'message': 'Request body is too large'}),
    headers: const {
      'Content-Type': 'application/json; charset=UTF-8',
      'Cache-Control': 'no-store',
    },
  );
}
