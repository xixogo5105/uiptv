import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'sqlite_desktop_api_account_store.dart';
import 'stalker_mac_verification_service.dart';

/// Validates the Java MAC-verification route contract. Actual verification
/// requires the provider handshake service, which is not yet wired here.
class DesktopApiMacVerificationShelfHandler {
  DesktopApiMacVerificationShelfHandler({
    required this.accounts,
    StalkerMacVerificationService? verifier,
  }) : verifier = verifier ?? StalkerMacVerificationService();

  static const int _maximumBodyBytes = 8 * 1024 * 1024;
  final SqliteDesktopApiAccountStore accounts;
  final StalkerMacVerificationService verifier;

  Future<Response> call(Request request, String accountId) async {
    if (request.method.toUpperCase() != 'POST') {
      return Response(
        HttpStatus.methodNotAllowed,
        body: jsonEncode({'error': 'Method not allowed'}),
        headers: {..._headers, 'Allow': 'POST'},
      );
    }
    if (accountId.trim().isEmpty || accountId.contains('/')) {
      return _error(400, 'A valid account ID is required');
    }
    final raw = await _readBody(request);
    if (raw is Response) return raw;
    dynamic decoded;
    try {
      decoded = jsonDecode(raw as String);
    } on FormatException {
      return _error(400, 'A valid JSON request body is required');
    }
    if (decoded is! Map) {
      return _error(400, 'A valid JSON request body is required');
    }
    final body = Map<String, Object?>.from(decoded);
    if (body.keys.any((key) => key != 'macAddress')) {
      return _error(400, 'Unsupported MAC verification field');
    }
    final rawMac = body['macAddress'];
    final macAddress = rawMac is String ? rawMac.trim() : '';
    if (macAddress.isEmpty || macAddress.length > 128) {
      return _error(400, 'A valid MAC address is required');
    }
    final account = accounts.stalkerVerificationContext(accountId);
    if (account == null) return _error(404, 'Account not found');
    if (account['type'] != 'STALKER_PORTAL') {
      return _error(
        400,
        'MAC verification is only supported for Stalker Portal accounts',
      );
    }
    try {
      final result = await verifier.verify(account, macAddress);
      return Response.ok(
        jsonEncode({
          'macAddress': macAddress,
          'valid': result.valid,
          'expiryDate': result.expiryDate,
          'status': result.status,
        }),
        headers: _headers,
      );
    } on Object {
      return _error(502, 'Unable to verify MAC address');
    }
  }

  Future<dynamic> _readBody(Request request) async {
    try {
      final bytes = await request.read().fold<List<int>>(<int>[], (all, chunk) {
        if (all.length + chunk.length > _maximumBodyBytes) {
          throw const _TooLarge();
        }
        return all..addAll(chunk);
      });
      return utf8.decode(bytes);
    } on _TooLarge {
      return _error(413, 'Request body is too large');
    } on FormatException {
      return _error(400, 'A valid JSON request body is required');
    }
  }

  Response _error(int status, String message) =>
      Response(status, body: jsonEncode({'error': message}), headers: _headers);

  static const _headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  };
}

class _TooLarge implements Exception {
  const _TooLarge();
}
