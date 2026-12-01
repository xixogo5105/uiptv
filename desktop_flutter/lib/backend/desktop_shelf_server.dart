import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'desktop_api_security.dart';
import 'lan_access_policy.dart';
import 'local_https_certificate_store.dart';
import 'local_request_origin_policy.dart';
import 'server_addressing.dart';

/// Runs a Shelf application on loopback HTTP and, when enabled, HTTPS.
///
/// LAN interfaces are only bound by the TLS listener. Requests from non-loopback
/// peers are checked by [LanAccessPolicy] before they reach route handlers.
class DesktopShelfServer {
  DesktopShelfServer({
    required this.handler,
    required this.addressing,
    required this.accessPolicy,
    this.apiSecurityFilter = const DesktopApiSecurityFilter(null),
    this.originPolicy = const LocalRequestOriginPolicy(),
    LocalHttpsCertificateStore? certificateStore,
  }) : certificateStore = certificateStore ?? LocalHttpsCertificateStore();

  final Handler handler;
  final ServerAddressing addressing;
  final LanAccessPolicy accessPolicy;
  final DesktopApiSecurityFilter apiSecurityFilter;
  final LocalRequestOriginPolicy originPolicy;
  final LocalHttpsCertificateStore certificateStore;

  HttpServer? _httpServer;
  final List<HttpServer> _httpsServers = [];

  bool get isRunning => _httpServer != null || _httpsServers.isNotEmpty;
  int get httpPort => _httpServer?.port ?? 0;
  int get httpsPort => _httpsServers.isEmpty ? 0 : _httpsServers.first.port;

  Future<void> start() async {
    if (isRunning) return;
    final httpPort = _port(secure: false);
    final httpServer = await HttpServer.bind(
      _address(addressing.httpBindAddresses.first),
      httpPort,
    );
    _httpServer = httpServer;
    shelf_io.serveRequests(
      httpServer,
      _guard(secure: false),
      poweredByHeader: null,
    );

    if (!addressing.httpsEnabled) return;
    try {
      final hosts = addressing.bindAddresses;
      final securePort = _port(secure: true);
      final certificate = certificateStore.certificateForHosts(hosts);
      final context = SecurityContext()
        ..useCertificateChainBytes(certificate.certificatePem)
        ..usePrivateKeyBytes(certificate.privateKeyPem);
      for (final host in hosts) {
        final server = await HttpServer.bindSecure(
          _address(host),
          securePort,
          context,
        );
        _httpsServers.add(server);
        shelf_io.serveRequests(
          server,
          _guard(secure: true),
          poweredByHeader: null,
        );
      }
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    final servers = <HttpServer>[?_httpServer, ..._httpsServers];
    _httpServer = null;
    _httpsServers.clear();
    await Future.wait(servers.map((server) => server.close(force: true)));
  }

  Handler _guard({required bool secure}) => (request) {
    final originDecision = originPolicy.authorize((
      scheme: secure ? 'https' : 'http',
      hostHeader: request.headers['host'],
      originHeader: request.headers['origin'],
      fetchSite: request.headers['sec-fetch-site'],
      serverPort: secure ? httpsPort : httpPort,
      allowedHosts: {
        ...addressing.httpBindAddresses,
        ...addressing.bindAddresses,
      }.toSet(),
    ));
    if (!originDecision.allowed) {
      return Response(
        originDecision.statusCode ?? HttpStatus.forbidden,
        headers: const {'Cache-Control': 'no-store'},
      );
    }
    final connection = request.context['shelf.io.connection_info'];
    final remoteAddress = connection is HttpConnectionInfo
        ? connection.remoteAddress.address
        : null;
    final apiDecision = apiSecurityFilter.authorize(
      requestUri: request.requestedUri.toString(),
      remoteAddress: remoteAddress,
      authorization: request.headers['authorization'],
    );
    if (!apiDecision.allowed) {
      return Response(
        apiDecision.statusCode ?? HttpStatus.forbidden,
        body: jsonEncode({'error': apiDecision.error ?? 'Forbidden'}),
        headers: const {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      );
    }
    final decision = accessPolicy.authorize((
      remoteAddress: remoteAddress,
      secure: secure,
      path: request.requestedUri.path,
      authorization: request.headers['authorization'],
    ));
    if (!decision.allowed) {
      return Response(
        decision.statusCode ?? HttpStatus.forbidden,
        headers: {
          if (decision.authenticateChallenge != null)
            HttpHeaders.wwwAuthenticateHeader: decision.authenticateChallenge!,
          if (decision.retryAfter != null)
            HttpHeaders.retryAfterHeader: decision.retryAfter!,
          'Cache-Control': 'no-store',
        },
      );
    }
    return handler(request);
  };

  int _port({required bool secure}) {
    try {
      final configuration = addressing;
      final configured = secure
          ? configuration.secureLocalUrl
          : configuration.localUrl;
      final port = Uri.parse(configured).port;
      if (port >= 0 && port <= 65535) return port;
    } on Object {
      // Addressing applies the same defaults as the Java service.
    }
    return secure ? 8443 : 8888;
  }

  InternetAddress _address(String host) =>
      InternetAddress.tryParse(host) ??
      (throw FormatException('Invalid server bind address: $host'));
}
