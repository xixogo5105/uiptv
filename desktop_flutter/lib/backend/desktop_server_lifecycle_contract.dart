import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'local_https_certificate_store.dart';

/// Loopback server lifecycle and desktop health endpoint behavior.
class DesktopServerLifecycleContract {
  DesktopServerLifecycleContract({LocalHttpsCertificateStore? certificateStore})
    : _runtime = _DesktopServerRuntime(
        certificateStore ?? LocalHttpsCertificateStore(),
      );

  final _DesktopServerRuntime _runtime;

  String getHttpPort(String? configuredPort) =>
      _configuredPort(configuredPort, defaultPort: '8888');

  String getHttpsPort(String? configuredPort) =>
      _configuredPort(configuredPort, defaultPort: '8443');

  String _configuredPort(
    String? configuredPort, {
    required String defaultPort,
  }) {
    final value = configuredPort?.trim();
    return value == null || value.isEmpty ? defaultPort : value;
  }

  Future<void> start({
    required String httpPort,
    String? httpsPort,
    bool httpsEnabled = false,
  }) => _runtime.start(
    httpPort: httpPort,
    httpsPort: httpsPort,
    httpsEnabled: httpsEnabled,
  );

  Future<bool> ensureStarted({
    required String httpPort,
    String? httpsPort,
    bool httpsEnabled = false,
  }) => _runtime.ensureStarted(
    httpPort: httpPort,
    httpsPort: httpsPort,
    httpsEnabled: httpsEnabled,
  );

  bool get isRunning => _runtime.isRunning;

  Future<void> stop() => _runtime.stop();

  int get desktopApiPort => _runtime.desktopApiPort;

  String get desktopApiLoopbackUrl => _runtime.desktopApiLoopbackUrl;

  String get desktopApiToken => _runtime.desktopApiToken;

  Future<int> desktopApiHealthStatus({String? bearerToken}) =>
      _runtime.desktopApiHealthStatus(bearerToken: bearerToken);

  Future<int> httpsManifestStatus(int port) =>
      _runtime.httpsManifestStatus(port);

  bool httpsCertificateFilesAreOwnerOnly() =>
      _runtime.httpsCertificateFilesAreOwnerOnly();
}

class _DesktopServerRuntime {
  _DesktopServerRuntime(this.certificateStore);

  final LocalHttpsCertificateStore certificateStore;
  HttpServer? _httpServer;
  HttpServer? _desktopApiServer;
  HttpServer? _httpsServer;
  String? _token;

  bool get isRunning => _desktopApiServer != null;

  int get desktopApiPort => _desktopApiServer?.port ?? 0;

  String get desktopApiLoopbackUrl => _desktopApiServer == null
      ? ''
      : 'http://127.0.0.1:${_desktopApiServer!.port}';

  String get desktopApiToken => _token ?? '';

  Future<void> start({
    required String httpPort,
    String? httpsPort,
    bool httpsEnabled = false,
  }) async {
    if (isRunning) return;

    final parsedHttpPort = int.tryParse(httpPort.trim());
    if (parsedHttpPort == null ||
        parsedHttpPort < 0 ||
        parsedHttpPort > 65535) {
      throw FormatException('Invalid HTTP server port: $httpPort');
    }
    try {
      _httpServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        parsedHttpPort,
      );
      _httpServer!.listen((request) => request.response.close());
    } on SocketException {
      // The desktop API remains available when the configured web port is busy.
      _httpServer = null;
    }

    try {
      _desktopApiServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      _token = _newToken();
      _desktopApiServer!.listen(_handleDesktopApiRequest);
    } catch (_) {
      await _httpServer?.close(force: true);
      _httpServer = null;
      rethrow;
    }

    if (httpsEnabled) {
      final parsedHttpsPort = int.tryParse((httpsPort ?? '8443').trim());
      if (parsedHttpsPort == null ||
          parsedHttpsPort < 0 ||
          parsedHttpsPort > 65535) {
        await stop();
        throw FormatException('Invalid HTTPS server port: $httpsPort');
      }
      final certificate = certificateStore.certificateForHosts(const [
        '127.0.0.1',
        '::1',
        'localhost',
      ]);
      final context = SecurityContext()
        ..useCertificateChainBytes(certificate.certificatePem)
        ..usePrivateKeyBytes(certificate.privateKeyPem);
      try {
        _httpsServer = await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4,
          parsedHttpsPort,
          context,
        );
        _httpsServer!.listen(_handleHttpsRequest);
      } on SocketException {
        // HTTP and the desktop API remain available when HTTPS is unavailable.
        _httpsServer = null;
      }
    }
  }

  Future<bool> ensureStarted({
    required String httpPort,
    String? httpsPort,
    bool httpsEnabled = false,
  }) async {
    if (isRunning) return false;
    await start(
      httpPort: httpPort,
      httpsPort: httpsPort,
      httpsEnabled: httpsEnabled,
    );
    return isRunning;
  }

  Future<void> stop() async {
    final api = _desktopApiServer;
    final http = _httpServer;
    final https = _httpsServer;
    _desktopApiServer = null;
    _httpServer = null;
    _httpsServer = null;
    _token = null;
    await Future.wait([
      if (api != null) api.close(force: true),
      if (http != null) http.close(force: true),
      if (https != null) https.close(force: true),
    ]);
  }

  Future<int> httpsManifestStatus(int port) async {
    final client = HttpClient()
      ..badCertificateCallback = (certificate, host, certificatePort) =>
          host == '127.0.0.1' && certificatePort == port;
    try {
      final request = await client.getUrl(
        Uri(
          scheme: 'https',
          host: '127.0.0.1',
          port: port,
          path: '/manifest.json',
        ),
      );
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  bool httpsCertificateFilesAreOwnerOnly() =>
      certificateStore.filesAreOwnerOnly();

  Future<int> desktopApiHealthStatus({String? bearerToken}) async {
    final url = desktopApiLoopbackUrl;
    if (url.isEmpty) throw StateError('Desktop API server is not running');
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse('$url/api/v1/health'));
      if (bearerToken != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $bearerToken',
        );
      }
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close(force: true);
    }
  }

  void _handleDesktopApiRequest(HttpRequest request) {
    if (request.uri.path != '/api/v1/health') {
      request.response.statusCode = HttpStatus.notFound;
    } else {
      final authorization = request.headers.value(
        HttpHeaders.authorizationHeader,
      );
      request.response.statusCode = authorization == 'Bearer $_token'
          ? HttpStatus.ok
          : HttpStatus.unauthorized;
    }
    unawaited(request.response.close());
  }

  void _handleHttpsRequest(HttpRequest request) {
    if (request.uri.path != '/manifest.json') {
      request.response.statusCode = HttpStatus.notFound;
    } else {
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
    }
    unawaited(request.response.close());
  }

  String _newToken() {
    final random = Random.secure();
    return base64UrlEncode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }
}
