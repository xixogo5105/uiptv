import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'app/uiptv_desktop_app.dart';
import 'backend/desktop_backend_database.dart';
import 'backend/desktop_backend_server_runtime.dart';
import 'backend/sqlite_desktop_api_settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await DesktopBackendDatabase.open(
    readAsset: rootBundle.loadString,
  );
  final token = _desktopApiToken();
  final backendServer = await DesktopBackendServerRuntime.create(
    database: database,
    readAsset: rootBundle.load,
    apiToken: token,
  );
  final settings = SqliteDesktopApiSettingsStore(database: database.connection)
      .read();
  if (settings['autoRunServerOnStartup'] == true) {
    try {
      await backendServer.start();
    } on Object catch (error) {
      stderr.writeln('Unable to start the configured local web server: $error');
    }
  }
  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(true);
  MediaKit.ensureInitialized();
  await windowManager.setTitle('Favourite - UIPTV');
  //await windowManager.setMinimumSize(const Size(640, 640));
  // The macOS runner sets its frame before Dart starts. Linux can be
  // maximized while its top-level window is still hidden. Windows reveals the
  // first frame maximized from its native runner.
  if (Platform.isLinux) await windowManager.maximize();
  runApp(
    UiptvDesktopApp(
      database: database,
      backendServer: backendServer,
      desktopApiToken: token,
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_showInitialWindow());
  });
}

String _desktopApiToken() {
  final configured =
      Platform.environment['UIPTV_API_TOKEN'] ??
      const String.fromEnvironment('UIPTV_API_TOKEN');
  if (configured.trim().isNotEmpty) return configured;
  final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  try {
    return base64Url.encode(bytes).replaceAll('=', '');
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

Future<void> _showInitialWindow() async {
  await windowManager.show();
  await windowManager.focus();
}
