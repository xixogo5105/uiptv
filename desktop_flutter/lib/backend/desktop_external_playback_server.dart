import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

/// Loopback-only lifecycle for the composed external playback routes.
class DesktopExternalPlaybackServer {
  DesktopExternalPlaybackServer(this.handler);

  final Handler handler;
  HttpServer? _server;

  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;
  String get baseUrl => _server == null ? '' : 'http://127.0.0.1:$port';

  Future<bool> start({required int port}) async {
    if (_server != null) return false;
    if (port < 0 || port > 65535) {
      throw ArgumentError.value(port, 'port', 'must be 0..65535');
    }
    _server = await shelf_io.serve(
      handler,
      InternetAddress.loopbackIPv4,
      port,
      poweredByHeader: null,
    );
    return true;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }
}
