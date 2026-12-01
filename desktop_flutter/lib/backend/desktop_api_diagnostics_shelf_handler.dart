import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'desktop_api_gateway_policy.dart';

/// Java-compatible runtime metadata and redacted app/web log endpoints.
class DesktopApiDiagnosticsShelfHandler {
  DesktopApiDiagnosticsShelfHandler({
    DesktopApiLogBuffer? appLogs,
    DesktopApiLogBuffer? webLogs,
  }) : appLogs = appLogs ?? DesktopApiLogBuffer(),
       webLogs = webLogs ?? DesktopApiLogBuffer();

  static const projectUrl = 'https://github.com/xixogo5105/uiptv';
  static const helpUrl = '$projectUrl/blob/main/GUIDE.md';
  static const releaseUrl = '$projectUrl/releases';

  final DesktopApiLogBuffer appLogs;
  final DesktopApiLogBuffer webLogs;

  void appendAppLog(String message) => appLogs.append(message);
  void appendWebLog(String message) => webLogs.append(message);

  Response call(Request request) {
    final path = request.requestedUri.path;
    final method = request.method.toUpperCase();
    if (path == '/api/v1/about') {
      if (method != 'GET') return _methodNotAllowed('GET');
      const version = String.fromEnvironment(
        'UIPTV_VERSION',
        defaultValue: 'unknown',
      );
      return _json(200, {
        'version': version,
        // Retain the Java response keys for existing web clients while
        // reporting that the runtime is Dart based.
        'javaVersion': 'N/A',
        'vmName': 'Dart VM',
        'osName': Platform.operatingSystemVersion,
        'osArch': Abi.current().toString(),
        'projectUrl': projectUrl,
        'helpUrl': helpUrl,
        'releaseUrl': releaseUrl,
      });
    }
    if (path != '/api/v1/logs') return _json(404, {'error': 'Not found'});
    final source = request.requestedUri.queryParameters['source'];
    if (source != null &&
        source.trim().isNotEmpty &&
        source.toLowerCase() != 'app' &&
        source.toLowerCase() != 'web') {
      return _json(400, {'error': 'Unsupported log source'});
    }
    final selected = source?.toLowerCase() == 'web' ? webLogs : appLogs;
    if (method == 'GET') return _json(200, {'lines': selected.readAll()});
    if (method == 'DELETE') {
      selected.clear();
      return _json(200, {'status': 'ok'});
    }
    return _methodNotAllowed('GET, DELETE');
  }

  Response _methodNotAllowed(String allow) => Response(
    HttpStatus.methodNotAllowed,
    body: jsonEncode({'error': 'Method not allowed'}),
    headers: {..._headers, 'Allow': allow},
  );

  Response _json(int status, Object value) =>
      Response(status, body: jsonEncode(value), headers: _headers);

  static const _headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  };
}
