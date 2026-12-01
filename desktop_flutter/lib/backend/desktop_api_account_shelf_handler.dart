import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_api_account_store.dart';

/// Shelf adapter for the durable `/api/v1/accounts` operations.
///
/// The adapter leaves other Desktop API routes to [fallback], allowing a
/// production router to compose account persistence with the remaining
/// application services without fabricating account data.
class DesktopApiAccountShelfHandler {
  const DesktopApiAccountShelfHandler({
    required this.accounts,
    required this.fallback,
    this.maxRequestBodyBytes = 8 * 1024 * 1024,
  });

  final SqliteDesktopApiAccountStore accounts;
  final Handler fallback;
  final int maxRequestBodyBytes;

  Future<Response> call(Request request) async {
    final path = request.requestedUri.path;
    if (path == '/api/v1/accounts') return _collection(request);
    if (!path.startsWith('/api/v1/accounts/')) return fallback(request);

    final accountPath = path.substring('/api/v1/accounts/'.length);
    if (accountPath == 'import' || accountPath.endsWith('/verify-mac')) {
      return fallback(request);
    }
    if (accountPath.isEmpty || accountPath.contains('/')) {
      return _error(HttpStatus.badRequest, 'A valid account ID is required');
    }
    return _resource(request, accountPath);
  }

  Future<Response> _collection(Request request) async {
    switch (request.method.toUpperCase()) {
      case 'GET':
        return _json(HttpStatus.ok, accounts.summaries());
      case 'POST':
        final body = await _readJsonBody(request);
        if (body.response != null) return body.response!;
        try {
          final id = accounts.create(body.value!);
          final details = accounts.details(id);
          if (details == null) {
            return _error(
              HttpStatus.unprocessableEntity,
              'Unable to create account',
            );
          }
          return _json(HttpStatus.created, details);
        } on ArgumentError catch (error) {
          return _error(HttpStatus.badRequest, _argumentMessage(error));
        } on Object {
          return _error(
            HttpStatus.unprocessableEntity,
            'Unable to create account',
          );
        }
      default:
        return _methodNotAllowed('GET,POST');
    }
  }

  Future<Response> _resource(Request request, String databaseId) async {
    switch (request.method.toUpperCase()) {
      case 'GET':
        final details = accounts.details(databaseId);
        return details == null
            ? _error(HttpStatus.notFound, 'Account not found')
            : _json(HttpStatus.ok, details);
      case 'PUT':
        final body = await _readJsonBody(request);
        if (body.response != null) return body.response!;
        try {
          final details = accounts.update(databaseId, body.value!);
          return details == null
              ? _error(HttpStatus.notFound, 'Account not found')
              : _json(HttpStatus.ok, details);
        } on ArgumentError catch (error) {
          return _error(HttpStatus.badRequest, _argumentMessage(error));
        } on Object {
          return _error(
            HttpStatus.unprocessableEntity,
            'Unable to save account changes',
          );
        }
      case 'DELETE':
        return accounts.delete(databaseId)
            ? _json(HttpStatus.ok, {'status': 'deleted'})
            : _error(HttpStatus.notFound, 'Account not found');
      default:
        return _methodNotAllowed('GET,PUT,DELETE');
    }
  }

  Future<({Map<String, Object?>? value, Response? response})> _readJsonBody(
    Request request,
  ) async {
    final declaredLength = int.tryParse(
      request.headers[HttpHeaders.contentLengthHeader] ?? '',
    );
    if (declaredLength != null && declaredLength > maxRequestBodyBytes) {
      return (
        value: null,
        response: _error(
          HttpStatus.requestEntityTooLarge,
          'Request body is too large',
        ),
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxRequestBodyBytes) {
        return (
          value: null,
          response: _error(
            HttpStatus.requestEntityTooLarge,
            'Request body is too large',
          ),
        );
      }
      builder.add(chunk);
    }
    try {
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is! Map) {
        return (
          value: null,
          response: _error(
            HttpStatus.badRequest,
            'A valid JSON request body is required',
          ),
        );
      }
      return (value: Map<String, Object?>.from(decoded), response: null);
    } on FormatException {
      return (
        value: null,
        response: _error(
          HttpStatus.badRequest,
          'A valid JSON request body is required',
        ),
      );
    } on TypeError {
      return (
        value: null,
        response: _error(
          HttpStatus.badRequest,
          'A valid JSON request body is required',
        ),
      );
    }
  }

  String _argumentMessage(ArgumentError error) =>
      error.message?.toString() ?? 'Invalid account request';

  Response _methodNotAllowed(String allow) => _json(
    HttpStatus.methodNotAllowed,
    {'error': 'Method not allowed'},
  ).change(headers: {'Allow': allow});

  Response _error(int statusCode, String message) =>
      _json(statusCode, {'error': message});

  Response _json(int statusCode, Object body) => Response(
    statusCode,
    body: jsonEncode(body),
    headers: const {'Content-Type': 'application/json; charset=utf-8'},
  );
}
