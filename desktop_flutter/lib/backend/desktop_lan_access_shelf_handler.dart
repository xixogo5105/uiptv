import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

/// Local authenticated control for LAN listener pairing.
class DesktopLanAccessShelfHandler {
  const DesktopLanAccessShelfHandler({
    required this.isEnabled,
    required this.setEnabled,
    this.maxRequestBodyBytes = 8192,
  });

  final bool Function() isEnabled;
  final Future<String?> Function(bool enabled) setEnabled;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    if (request.requestedUri.path != '/api/v1/settings/lan') {
      return Response.notFound('');
    }
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _json(HttpStatus.ok, {'enabled': isEnabled()});
      case 'POST':
        final body = await _readBody(request);
        if (body.response != null) return body.response!;
        final action = (body.value!['action'] as String? ?? '').toLowerCase();
        if (action != 'enable' && action != 'disable') {
          return _json(HttpStatus.badRequest, {
            'error': 'action must be enable or disable',
          });
        }
        try {
          final enabled = action == 'enable';
          final key = await setEnabled(enabled);
          return _json(HttpStatus.ok, {
            'enabled': enabled,
            ...?(key == null ? null : {'accessKey': key}),
          });
        } on Object {
          return _json(HttpStatus.conflict, {
            'error': 'Unable to change LAN access settings',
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

  Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}
