import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';
import '../backend/desktop_backend_database.dart';
import '../backend/desktop_backend_server_runtime.dart';
import '../backend/desktop_api_gateway_http.dart';
import '../backend/sqlite_desktop_api_account_store.dart';
import '../backend/sqlite_desktop_api_catalog_store.dart';
import '../backend/sqlite_desktop_api_settings_store.dart';
import '../backend/sqlite_desktop_publication_store.dart';
import '../backend/sqlite_bookmark_category_store.dart';
import '../backend/sqlite_recent_bookmark_store.dart';
import '../backend/sqlite_desktop_bookmark_store.dart';
import '../screens/uiptv_desktop_shell.dart';

double uiptvUiZoomScale(int zoomPercent) => zoomPercent / 100.0;

ThemeData buildUiptvTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  const seedBlue = Color(0xFF2B59C3);
  final baseScheme = ColorScheme.fromSeed(
    seedColor: seedBlue,
    brightness: brightness,
    surface: isDark ? const Color(0xFF1B1F23) : Colors.white,
  );
  final primaryColor = isDark
      ? const Color(0xFF8AA8FF)
      : const Color(0xFF2B59C3);
  final onPrimaryColor = isDark ? const Color(0xFF0C2052) : Colors.white;
  final primaryContainerColor = isDark
      ? const Color(0xFF263B70)
      : const Color(0xFFDCE4FF);
  final onPrimaryContainerColor = isDark
      ? const Color(0xFFDCE4FF)
      : const Color(0xFF0A1D4D);
  final secondaryColor = isDark
      ? const Color(0xFFA0B4E8)
      : const Color(0xFF4A5D8F);
  final secondaryContainerColor = isDark
      ? const Color(0xFF213159)
      : const Color(0xFFE4EAFF);
  final onSecondaryContainerColor = isDark
      ? const Color(0xFFDCE4FF)
      : const Color(0xFF14244B);
  final borderColor = isDark
      ? const Color(0xFF333B44)
      : const Color(0xFFD6DEE8);
  final glassSurface = baseScheme.surface.withValues(
    alpha: isDark ? 0.90 : 0.88,
  );
  final glassBorder = borderColor.withValues(alpha: isDark ? 0.72 : 0.72);
  final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF111827);
  final secondaryTextColor = isDark
      ? const Color(0xFFA8B3C2)
      : const Color(0xFF5F6B7A);

  final colorScheme = baseScheme.copyWith(
    primary: primaryColor,
    onPrimary: onPrimaryColor,
    primaryContainer: primaryContainerColor,
    onPrimaryContainer: onPrimaryContainerColor,
    secondary: secondaryColor,
    secondaryContainer: secondaryContainerColor,
    onSecondaryContainer: onSecondaryContainerColor,
    onSurface: textColor,
    onSurfaceVariant: secondaryTextColor,
    outline: borderColor,
    outlineVariant: isDark ? const Color(0xFF2B323B) : const Color(0xFFE2E8F0),
    surfaceContainerLow: isDark
        ? const Color(0xFF1F242A)
        : const Color(0xFFF8FAFC),
    surfaceContainer: isDark
        ? const Color(0xFF232930)
        : const Color(0xFFF1F5F9),
    surfaceContainerHigh: isDark
        ? const Color(0xFF2A313A)
        : const Color(0xFFE8EEF5),
    surfaceContainerHighest: isDark
        ? const Color(0xFF313944)
        : const Color(0xFFDEE6F0),
  );

  final theme = ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    brightness: brightness,
    colorScheme: colorScheme,
    hoverColor: primaryColor.withValues(alpha: 0.08),
    highlightColor: primaryColor.withValues(alpha: 0.14),
    splashColor: primaryColor.withValues(alpha: 0.12),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: isDark
          ? const Color(0xFFE7EAED)
          : const Color(0xFF111820),
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    scaffoldBackgroundColor: isDark
        ? const Color(0xFF11161B)
        : const Color(0xFFF3F7FC),
    dividerColor: isDark ? const Color(0xFF2E353E) : const Color(0xFFE2E8F0),
    dividerTheme: DividerThemeData(
      color: isDark ? const Color(0xFF2E353E) : const Color(0xFFE2E8F0),
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: glassSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: glassBorder),
        borderRadius: BorderRadius.circular(12),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: glassSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: glassBorder),
        borderRadius: BorderRadius.circular(14),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: isDark ? const Color(0xFF252C34) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: borderColor),
        borderRadius: BorderRadius.circular(10),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: (isDark ? const Color(0xFF232A32) : Colors.white).withValues(
        alpha: 0.92,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      labelStyle: const TextStyle(fontSize: 14),
      floatingLabelStyle: const TextStyle(fontSize: 14),
      hintStyle: const TextStyle(fontSize: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return onPrimaryColor;
        return isDark ? const Color(0xFFB0BAC5) : Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return primaryColor;
        return isDark ? const Color(0xFF39424D) : const Color(0xFFCBD5E1);
      }),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return primaryColor;
        return secondaryTextColor;
      }),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return primaryColor;
        return null;
      }),
      checkColor: WidgetStateProperty.all(onPrimaryColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colorScheme.surfaceContainer,
      selectedColor: primaryContainerColor,
      labelStyle: TextStyle(fontSize: 12.5, color: textColor),
      side: BorderSide(color: borderColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      fontFamily: 'Roboto',
      bodyColor: textColor,
      displayColor: textColor,
    ),
    primaryTextTheme: theme.primaryTextTheme.apply(
      fontFamily: 'Roboto',
      bodyColor: textColor,
      displayColor: textColor,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primaryColor,
        foregroundColor: onPrimaryColor,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: isDark
            ? const Color(0xFF232930)
            : Colors.white.withValues(alpha: 0.85),
        foregroundColor: textColor,
        side: BorderSide(color: borderColor),
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primaryColor,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        shape: const StadiumBorder(),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return primaryContainerColor;
          }
          return colorScheme.surfaceContainerLow;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return onPrimaryContainerColor;
          }
          return textColor;
        }),
        side: WidgetStateProperty.all(BorderSide(color: borderColor)),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        visualDensity: VisualDensity.standard,
      ),
    ),
  );
}

class UiptvDesktopApp extends StatefulWidget {
  const UiptvDesktopApp({
    required this.database,
    required this.backendServer,
    required this.desktopApiToken,
    super.key,
  });

  final DesktopBackendDatabase database;
  final DesktopBackendServerRuntime backendServer;
  final String desktopApiToken;

  @override
  State<UiptvDesktopApp> createState() => _UiptvDesktopAppState();
}

class _UiptvDesktopAppState extends State<UiptvDesktopApp> {
  late final UiptvApiClient _api;
  ThemeMode _themeMode = ThemeMode.system;
  int _uiZoomPercent = 100;

  @override
  void initState() {
    super.initState();
    final token =
        Platform.environment['UIPTV_API_TOKEN'] ?? widget.desktopApiToken;
    _api = UiptvApiClient(
      baseUrl: widget.backendServer.localBaseUrl,
      bearerToken: token,
      inProcessHandler: widget.backendServer.router.call,
      accountStore: SqliteDesktopApiAccountStore(
        database: widget.database.connection,
      ),
      settingsStore: SqliteDesktopApiSettingsStore(
        database: widget.database.connection,
      ),
      catalogStore: SqliteDesktopApiCatalogStore(
        database: widget.database.connection,
      ),
      uncachedCategoryLoader: widget.backendServer.xtremeUncachedCategories,
      publicationStore: SqliteDesktopPublicationStore(
        database: widget.database.connection,
      ),
      bookmarkCategoryStore: SqliteBookmarkCategoryStore(
        database: widget.database.connection,
      ),
      recentBookmarkStore: SqliteRecentBookmarkStore(
        database: widget.database.connection,
      ),
      bookmarkStore: SqliteDesktopBookmarkStore(
        database: widget.database.connection,
      ),
      serverControl: widget.backendServer.serverControl,
      setLanAccess: widget.backendServer.setLanAccessEnabled,
      remoteSyncService: widget.backendServer.remoteSync,
      epgService: widget.backendServer.epg,
      filterLockHandler: widget.backendServer.filterLock,
      cacheClearHandler: widget.backendServer.cacheClear,
      backupHandler: widget.backendServer.backups,
      accountImportHandler: widget.backendServer.accountImport,
      watchingNowHandler: widget.backendServer.watchingNowApi,
      playerService: widget.backendServer.player,
      macVerificationHandler: widget.backendServer.macVerification,
      cacheReloadHandler: widget.backendServer.cacheReloads,
      diagnosticsHandler: widget.backendServer.diagnostics,
      apiGatewayHandler: const DesktopApiV1GatewayHttpHandler(),
    );
    _loadThemeMode();
  }

  @override
  void dispose() {
    _api.close();
    unawaited(_shutdownBackend());
    super.dispose();
  }

  Future<void> _shutdownBackend() async {
    await widget.backendServer.stop();
    widget.database.close();
  }

  Future<void> _loadThemeMode() async {
    try {
      final settings = await _api.settings();
      if (mounted) {
        setState(() {
          _themeMode = switch (settings['themeMode'] as String? ?? 'system') {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          };
          _uiZoomPercent = (settings['uiZoomPercent'] as num?)?.toInt() ?? 100;
        });
      }
    } catch (_) {
      return;
    }
  }

  void _applyThemeMode(String value) {
    setState(() {
      _themeMode = switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    });
  }

  void _applyUiZoomPercent(int value) {
    setState(() => _uiZoomPercent = value);
  }

  @override
  Widget build(BuildContext context) {
    const initialStreamUrl = String.fromEnvironment('UIPTV_TEST_STREAM_URL');
    return MaterialApp(
      title: 'Favourite - UIPTV',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: buildUiptvTheme(Brightness.light),
      darkTheme: buildUiptvTheme(Brightness.dark),
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: TextScaler.linear(
              uiptvUiZoomScale(_uiZoomPercent) * 0.92,
            ),
          ),
          child: child!,
        );
      },
      home: UiptvDesktopShell(
        api: _api,
        initialStreamUrl: initialStreamUrl,
        onThemeModeChanged: _applyThemeMode,
        onUiZoomPercentChanged: _applyUiZoomPercent,
      ),
    );
  }
}
