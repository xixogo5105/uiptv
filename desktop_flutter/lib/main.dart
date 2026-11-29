import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'app/uiptv_desktop_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(true);
  MediaKit.ensureInitialized();
  await windowManager.setTitle('Favourite - UIPTV');
  await windowManager.setMinimumSize(const Size(640, 640));
  // The macOS runner sets its frame before Dart starts. Linux can be
  // maximized while its top-level window is still hidden. Windows reveals the
  // first frame maximized from its native runner.
  if (Platform.isLinux) await windowManager.maximize();
  runApp(const UiptvDesktopApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_showInitialWindow());
  });
}

Future<void> _showInitialWindow() async {
  await windowManager.show();
  await windowManager.focus();
}
