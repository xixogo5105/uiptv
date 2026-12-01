import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'desktop_server_control_service.dart';

/// Shelf implementation of Java's `/api/v1/settings/server` contract.
class DesktopServerControlShelfHandler {
  const DesktopServerControlShelfHandler({
    required this.control,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final DesktopServerControlService control;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/settings/server') {
      return Response.notFound('');
    }
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _json(HttpStatus.ok, control.status());
      case 'POST':
        final body = await _readBody(request);
        if (body.response != null) return body.response!;
        final action = (body.value!['action'] as String? ?? '').toLowerCase();
        if (action != 'start' && action != 'stop') {
          return _json(HttpStatus.badRequest, {
            'error': 'action must be start or stop',
          });
        }
        try {
          if (action == 'start') {
            await control.start();
          } else {
            // Let Shelf finish writing this response before closing its listener.
            Timer(
              const Duration(milliseconds: 50),
              () => unawaited(control.stop()),
            );
            return _json(HttpStatus.ok, {
              ...control.status(),
              'running': false,
            });
          }
          return _json(HttpStatus.ok, control.status());
        } on Object {
          return _json(HttpStatus.conflict, {
            'error': 'Unable to change the internal web server state',
          });
        }
      default:
        return _json(HttpStatus.methodNotAllowed, {
          'error': 'Method not allowed',
        }).change(headers: const {'Allow': 'GET,POST'});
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
