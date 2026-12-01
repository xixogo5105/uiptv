import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class DesktopHttpExchange {
  DesktopHttpExchange({
    required this.requestTarget,
    required this.method,
    Uint8List? requestBody,
  }) : requestBody = requestBody ?? Uint8List(0);

  final String requestTarget;
  final String method;
  final Uint8List requestBody;
  final Map<String, String> responseHeaders = {};
  Uint8List responseBody = Uint8List(0);
  int responseCode = -1;
}

class DesktopRequestBodyTooLargeException implements Exception {
  const DesktopRequestBodyTooLargeException(this.maxBytes);

  final int maxBytes;
}

/// HTTP helpers shared by the local API handlers.
class DesktopServerUtils {
  const DesktopServerUtils._();

  static const int maxRequestBodyBytes = 8 * 1024 * 1024;
  static const String _allowOrigin = 'Access-Control-Allow-Origin';
  static const String _contentType = 'Content-Type';

  static String? getParam(DesktopHttpExchange exchange, String key) {
    final uri = Uri.parse(exchange.requestTarget);
    final query = uri.hasQuery ? uri.query : null;
    if (query == null) return null;

    final params = Uri.splitQueryString(query);
    return params[key];
  }

  static String readRequestBodyText(DesktopHttpExchange exchange) =>
      utf8.decode(readRequestBodyBytes(exchange));

  static Uint8List readRequestBodyBytes(
    DesktopHttpExchange exchange, [
    int? maxBytes,
  ]) {
    final limit = maxBytes ?? maxRequestBodyBytes;
    if (limit < 0) {
      throw ArgumentError.value(limit, 'maxBytes', 'must not be negative');
    }
    if (exchange.requestBody.length > limit) {
      throw DesktopRequestBodyTooLargeException(limit);
    }
    return Uint8List.fromList(exchange.requestBody);
  }

  static String objectToJson(List<String>? rows) =>
      rows == null || rows.isEmpty ? '[]' : '[${rows.join(',')}]';

  static void generateJsonResponse(
    DesktopHttpExchange exchange,
    String response,
  ) => generateResponse(exchange, response, 'application/json', null);

  static void writeJsonResponse(
    DesktopHttpExchange exchange,
    int statusCode,
    String response,
  ) => _writeResponse(
    exchange,
    statusCode,
    response,
    'application/json; charset=UTF-8',
  );

  static void generateResponseText(
    DesktopHttpExchange exchange,
    int statusCode,
    String response,
  ) => _writeResponse(
    exchange,
    statusCode,
    response,
    'text/plain; charset=UTF-8',
  );

  static void writeBinaryResponse(
    DesktopHttpExchange exchange,
    int statusCode,
    Uint8List response,
    String contentType,
  ) {
    exchange.responseHeaders[_allowOrigin] = '*';
    exchange.responseHeaders[_contentType] = contentType;
    exchange.responseCode = statusCode;
    exchange.responseBody = Uint8List.fromList(response);
    exchange.responseHeaders['Content-length'] = exchange.responseBody.length
        .toString();
  }

  static void generateTs8Response(
    DesktopHttpExchange exchange,
    String response,
    String fileName,
  ) => generateResponse(exchange, response, 'video/mp2t', fileName);

  static void generateHtmlResponse(
    DesktopHttpExchange exchange,
    String response,
  ) => generateResponse(exchange, response, 'text/html', null);

  static void writeFileResponse(
    DesktopHttpExchange exchange,
    int statusCode,
    String filePath,
    String contentType,
  ) {
    final bytes = File(filePath).readAsBytesSync();
    exchange.responseHeaders[_allowOrigin] = '*';
    exchange.responseHeaders[_contentType] = contentType;
    exchange.responseHeaders['Content-length'] = bytes.length.toString();
    exchange.responseCode = statusCode;
    exchange.responseBody = Uint8List.fromList(bytes);
  }

  static void generateResponse(
    DesktopHttpExchange exchange,
    String response,
    String contentType,
    String? fileName,
  ) {
    if (exchange.method != 'GET') {
      exchange.responseHeaders['Allow'] = 'GET';
      exchange.responseCode = 405;
      exchange.responseBody = Uint8List(0);
      return;
    }

    exchange.responseHeaders[_allowOrigin] = '*';
    exchange.responseHeaders['Access-Control-Allow-Methods'] = 'GET';
    exchange.responseHeaders['Access-Control-Allow-Headers'] = '*';
    exchange.responseHeaders[_contentType] = contentType;
    if (fileName != null &&
        fileName.trim().isNotEmpty &&
        contentType == 'video/mp2t') {
      exchange.responseHeaders['Content-Disposition'] =
          'attachment; filename="${_safeFileName(fileName)}"';
      exchange.responseHeaders['Content-Transfer-Encoding'] = 'binary';
    }
    exchange.responseCode = 200;
    exchange.responseBody = Uint8List.fromList(utf8.encode(response));
    exchange.responseHeaders['Content-length'] = exchange.responseBody.length
        .toString();
  }

  static String _safeFileName(String fileName) =>
      fileName.replaceAll(RegExp(r'[\r\n";\\/]'), '_');

  static void _writeResponse(
    DesktopHttpExchange exchange,
    int statusCode,
    String response,
    String contentType,
  ) {
    exchange.responseHeaders[_allowOrigin] = '*';
    exchange.responseHeaders[_contentType] = contentType;
    exchange.responseCode = statusCode;
    exchange.responseBody = Uint8List.fromList(utf8.encode(response));
    exchange.responseHeaders['Content-length'] = exchange.responseBody.length
        .toString();
  }
}
