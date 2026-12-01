import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

import '../backend/sqlite_desktop_api_account_store.dart';
import '../backend/sqlite_desktop_api_catalog_store.dart';
import '../backend/desktop_xtreme_uncached_category_service.dart';
import '../backend/sqlite_desktop_api_settings_store.dart';
import '../backend/sqlite_desktop_publication_store.dart';
import '../backend/desktop_server_control_service.dart';
import '../backend/desktop_remote_sync_runtime_service.dart';
import '../backend/desktop_epg_runtime_service.dart';
import '../backend/sqlite_bookmark_category_store.dart';
import '../backend/desktop_api_gateway_http.dart';
import '../backend/sqlite_recent_bookmark_store.dart';
import '../backend/sqlite_desktop_bookmark_store.dart';
import '../backend/desktop_filter_lock_shelf_handler.dart';
import '../backend/desktop_api_cache_clear_shelf_handler.dart';
import '../backend/desktop_backup_shelf_handler.dart';
import '../backend/desktop_api_account_import_shelf_handler.dart';
import '../backend/desktop_player_runtime_service.dart';
import '../backend/desktop_api_mac_verification_shelf_handler.dart';
import '../backend/desktop_cache_reload_shelf_handler.dart';
import '../backend/desktop_api_diagnostics_shelf_handler.dart';

class UiptvApiException implements Exception {
  UiptvApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'UIPTV API $statusCode: $message';
}

class UiptvAccountSummary {
  UiptvAccountSummary({
    required this.dbId,
    required this.accountName,
    required this.type,
    required this.pinToTop,
    required this.cacheEnabled,
    required this.webPlaybackProxy,
    this.typeDisplay = '',
    this.categoryCount = 0,
    this.channelCount = 0,
    this.categoryCountDisplay = '',
    this.channelCountDisplay = '',
    this.expiryDate = '',
    this.expiryState = 'unknown',
    this.accountStatus = '',
    this.pinSvgStemPath = '',
    this.pinSvgHeadPath = '',
    this.pinSvgStemFill = '',
    this.pinSvgHeadFill = '',
    this.pinSvgScale = 0.075,
  });

  factory UiptvAccountSummary.fromJson(Map<String, dynamic> json) {
    return UiptvAccountSummary(
      dbId: json['dbId'] as String? ?? '',
      accountName: json['accountName'] as String? ?? '',
      type: json['type'] as String? ?? '',
      pinToTop: json['pinToTop'] as bool? ?? false,
      cacheEnabled: json['cacheEnabled'] as bool? ?? true,
      webPlaybackProxy: json['webPlaybackProxy'] as bool? ?? false,
      typeDisplay: json['typeDisplay'] as String? ?? '',
      categoryCount: json['categoryCount'] as int? ?? 0,
      channelCount: json['channelCount'] as int? ?? 0,
      categoryCountDisplay: json['categoryCountDisplay'] as String? ?? '',
      channelCountDisplay: json['channelCountDisplay'] as String? ?? '',
      expiryDate: json['expiryDate'] as String? ?? '',
      expiryState: json['expiryState'] as String? ?? 'unknown',
      accountStatus: json['accountStatus'] as String? ?? '',
      pinSvgStemPath: json['pinSvgStemPath'] as String? ?? '',
      pinSvgHeadPath: json['pinSvgHeadPath'] as String? ?? '',
      pinSvgStemFill: json['pinSvgStemFill'] as String? ?? '',
      pinSvgHeadFill: json['pinSvgHeadFill'] as String? ?? '',
      pinSvgScale: (json['pinSvgScale'] as num?)?.toDouble() ?? 0.075,
    );
  }

  final String dbId;
  final String accountName;
  final String type;
  final bool pinToTop;
  final bool cacheEnabled;
  final bool webPlaybackProxy;
  final String typeDisplay;
  final int categoryCount;
  final int channelCount;
  final String categoryCountDisplay;
  final String channelCountDisplay;
  final String expiryDate;
  final String expiryState;
  final String accountStatus;
  final String pinSvgStemPath;
  final String pinSvgHeadPath;
  final String pinSvgStemFill;
  final String pinSvgHeadFill;
  final double pinSvgScale;
}

class UiptvAccountImportResult {
  const UiptvAccountImportResult({
    required this.accounts,
    required this.verificationAccountIds,
  });

  final List<UiptvAccountSummary> accounts;
  final List<String> verificationAccountIds;
}

class UiptvCategorySummary {
  const UiptvCategorySummary({
    required this.dbId,
    required this.title,
    required this.alias,
    required this.activeSub,
  });

  factory UiptvCategorySummary.fromJson(Map<String, dynamic> json) {
    return UiptvCategorySummary(
      dbId: json['dbId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      alias: json['alias'] as String? ?? '',
      activeSub: json['activeSub'] as bool? ?? false,
    );
  }

  final String dbId;
  final String title;
  final String alias;
  final bool activeSub;
}

class UiptvChannelSummary {
  const UiptvChannelSummary({
    required this.dbId,
    required this.playbackId,
    required this.name,
    required this.number,
    required this.logo,
    required this.description,
    this.playable = true,
    this.isBookmarked = false,
    this.bookmarkId = '',
    this.watchingNow = false,
    this.watchingActionId = '',
    this.watched = false,
  });

  factory UiptvChannelSummary.fromJson(Map<String, dynamic> json) {
    return UiptvChannelSummary(
      dbId: json['dbId'] as String? ?? '',
      playbackId: json['playbackId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      number: json['number'] as String? ?? '',
      logo: json['logo'] as String? ?? '',
      description: json['description'] as String? ?? '',
      playable: json['playable'] as bool? ?? true,
      isBookmarked: json['isBookmarked'] as bool? ?? false,
      bookmarkId: json['bookmarkId'] as String? ?? '',
      watchingNow: json['watchingNow'] as bool? ?? false,
      watchingActionId: json['watchingActionId'] as String? ?? '',
      watched: json['watched'] as bool? ?? false,
    );
  }

  final String dbId;
  final String playbackId;
  final String name;
  final String number;
  final String logo;
  final String description;
  final bool playable;
  final bool isBookmarked;
  final String bookmarkId;
  final bool watchingNow;
  final String watchingActionId;
  final bool watched;
}

class UiptvChannelPage {
  const UiptvChannelPage({
    required this.items,
    required this.nextPage,
    required this.hasMore,
    required this.apiOffset,
  });

  final List<UiptvChannelSummary> items;
  final int nextPage;
  final bool hasMore;
  final int apiOffset;
}

class UiptvBookmarkSummary {
  const UiptvBookmarkSummary({
    required this.dbId,
    required this.categoryId,
    required this.channelName,
    required this.categoryTitle,
    required this.accountName,
    required this.logo,
    this.isBookmarked = true,
    this.playable = true,
    this.mode = 'itv',
  });

  factory UiptvBookmarkSummary.fromJson(Map<String, dynamic> json) {
    final dbId = json['dbId'] as String? ?? '';
    return UiptvBookmarkSummary(
      dbId: dbId,
      categoryId: json['categoryId'] as String? ?? '',
      channelName: json['channelName'] as String? ?? '',
      categoryTitle: json['categoryTitle'] as String? ?? '',
      accountName: json['accountName'] as String? ?? '',
      logo: json['logo'] as String? ?? '',
      isBookmarked:
          json['isBookmarked'] as bool? ?? !dbId.startsWith('recent:'),
      playable: json['playable'] as bool? ?? true,
      mode: json['mode'] as String? ?? 'itv',
    );
  }

  final String dbId;
  final String categoryId;
  final String channelName;
  final String categoryTitle;
  final String accountName;
  final String logo;
  final bool isBookmarked;
  final bool playable;
  final String mode;
}

class UiptvBookmarkCategory {
  const UiptvBookmarkCategory({required this.id, required this.name});

  factory UiptvBookmarkCategory.fromJson(Map<String, dynamic> json) {
    return UiptvBookmarkCategory(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
    );
  }

  final String id;
  final String name;
}

class UiptvWatchingNowEntry {
  const UiptvWatchingNowEntry({
    required this.isSeries,
    required this.playbackId,
    required this.accountName,
    required this.title,
    required this.image,
    required this.details,
    required this.season,
    required this.updatedAt,
  });

  final bool isSeries;
  final String playbackId;
  final String accountName;
  final String title;
  final String image;
  final String details;
  final String season;
  final int updatedAt;
}

class UiptvUpdateInfo {
  const UiptvUpdateInfo({
    required this.version,
    required this.url,
    required this.description,
    required this.isAvailable,
  });

  final String version;
  final String url;
  final String description;
  final bool isAvailable;
}

class UiptvWatchingNowEpisode {
  const UiptvWatchingNowEpisode({
    required this.playbackId,
    required this.title,
    required this.season,
    required this.episodeNum,
    required this.image,
    this.description = '',
    this.rating = '',
    this.releaseDate = '',
    this.watched = false,
  });

  factory UiptvWatchingNowEpisode.fromJson(Map<String, dynamic> json) {
    return UiptvWatchingNowEpisode(
      playbackId: json['playbackId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      season: json['season'] as String? ?? '',
      episodeNum: json['episodeNum'] as String? ?? '',
      image: json['image'] as String? ?? '',
      description: json['description'] as String? ?? '',
      rating: json['rating'] as String? ?? '',
      releaseDate: json['releaseDate'] as String? ?? '',
      watched: json['watched'] as bool? ?? false,
    );
  }

  final String playbackId;
  final String title;
  final String season;
  final String episodeNum;
  final String image;
  final String description;
  final String rating;
  final String releaseDate;
  final bool watched;

  UiptvWatchingNowEpisode copyWith({
    String? title,
    String? season,
    String? episodeNum,
    String? image,
    String? description,
    String? rating,
    String? releaseDate,
    bool? watched,
  }) => UiptvWatchingNowEpisode(
    playbackId: playbackId,
    title: title ?? this.title,
    season: season ?? this.season,
    episodeNum: episodeNum ?? this.episodeNum,
    image: image ?? this.image,
    description: description ?? this.description,
    rating: rating ?? this.rating,
    releaseDate: releaseDate ?? this.releaseDate,
    watched: watched ?? this.watched,
  );
}

class UiptvWatchingNowSnapshot {
  const UiptvWatchingNowSnapshot({
    required this.entries,
    required this.offset,
    required this.hasMoreSeries,
    required this.hasMoreVod,
  });

  final List<UiptvWatchingNowEntry> entries;
  final int offset;
  final bool hasMoreSeries;
  final bool hasMoreVod;
}

class UiptvApiClient {
  UiptvApiClient({
    required String baseUrl,
    required this.bearerToken,
    http.Client? httpClient,
    this.inProcessHandler,
    this.accountStore,
    this.settingsStore,
    this.catalogStore,
    this.uncachedCategoryLoader,
    this.publicationStore,
    this.serverControl,
    this.setLanAccess,
    this.remoteSyncService,
    this.epgService,
    this.bookmarkCategoryStore,
    this.recentBookmarkStore,
    this.bookmarkStore,
    this.filterLockHandler,
    this.cacheClearHandler,
    this.backupHandler,
    this.accountImportHandler,
    this.watchingNowHandler,
    this.playerService,
    this.macVerificationHandler,
    this.cacheReloadHandler,
    this.diagnosticsHandler,
    this.apiGatewayHandler,
  }) : _baseUrl = baseUrl.replaceFirst(RegExp(r'/$'), ''),
       _httpClient = httpClient ?? http.Client();

  final String _baseUrl;
  final String bearerToken;
  final http.Client _httpClient;
  final Handler? inProcessHandler;
  final SqliteDesktopApiAccountStore? accountStore;
  final SqliteDesktopApiSettingsStore? settingsStore;
  final SqliteDesktopApiCatalogStore? catalogStore;
  final DesktopXtremeUncachedCategoryService? uncachedCategoryLoader;
  final SqliteDesktopPublicationStore? publicationStore;
  final DesktopServerControlService? serverControl;
  final Future<String?> Function(bool enabled)? setLanAccess;
  final DesktopRemoteSyncRuntimeService? remoteSyncService;
  final DesktopEpgRuntimeService? epgService;
  final SqliteBookmarkCategoryStore? bookmarkCategoryStore;
  final SqliteRecentBookmarkStore? recentBookmarkStore;
  final SqliteDesktopBookmarkStore? bookmarkStore;
  final DesktopFilterLockShelfHandler? filterLockHandler;
  final DesktopApiCacheClearShelfHandler? cacheClearHandler;
  final DesktopBackupShelfHandler? backupHandler;
  final DesktopApiAccountImportShelfHandler? accountImportHandler;
  final Handler? watchingNowHandler;
  final DesktopPlayerRuntimeService? playerService;
  final DesktopApiMacVerificationShelfHandler? macVerificationHandler;
  final DesktopCacheReloadShelfHandler? cacheReloadHandler;
  final DesktopApiDiagnosticsShelfHandler? diagnosticsHandler;
  final DesktopApiV1GatewayHttpHandler? apiGatewayHandler;

  void close() => _httpClient.close();

  Future<Map<String, dynamic>> health() async {
    final gateway = apiGatewayHandler;
    if (gateway != null) {
      final result = gateway.handle(
        method: 'GET',
        requestTarget: '/api/v1/health',
      );
      if (result.statusCode < 200 || result.statusCode >= 300) {
        final decoded = jsonDecode(result.body);
        final message = decoded is Map
            ? '${decoded['error'] ?? 'Request failed'}'
            : 'Request failed';
        throw UiptvApiException(result.statusCode, message);
      }
      return Map<String, dynamic>.from(jsonDecode(result.body) as Map);
    }
    final json = await _get('/api/v1/health');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> settings() async {
    final store = settingsStore;
    if (store != null) return Map<String, dynamic>.from(store.read());
    final json = await _get('/api/v1/settings');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> updateSettings(
    Map<String, dynamic> updates,
  ) async {
    final store = settingsStore;
    if (store != null) {
      final status = store.save(updates);
      if (status != 200) {
        throw UiptvApiException(status, 'Invalid settings request');
      }
      return Map<String, dynamic>.from(store.read(restartRequired: true));
    }
    final json = await _request('PUT', '/api/v1/settings', body: updates);
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> internalServerStatus() async {
    final control = serverControl;
    if (control != null) return Map<String, dynamic>.from(control.status());
    final json = await _get('/api/v1/settings/server');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> setInternalServerRunning(bool running) async {
    final control = serverControl;
    if (control != null) {
      if (running) {
        await control.start();
      } else {
        await control.stop();
      }
      return Map<String, dynamic>.from(control.status());
    }
    final json = await _request(
      'POST',
      '/api/v1/settings/server',
      body: {'action': running ? 'start' : 'stop'},
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> setLanAccessEnabled(bool enabled) async {
    final update = setLanAccess;
    if (update != null) {
      final key = await update(enabled);
      return {
        'enabled': enabled,
        ...?(key == null ? null : {'accessKey': key}),
      };
    }
    final result = await _request(
      'POST',
      '/api/v1/settings/lan',
      body: {'action': enabled ? 'enable' : 'disable'},
    ) as Map;
    return Map<String, dynamic>.from(result);
  }

  Future<Map<String, dynamic>> filterLockStatus() async {
    if (filterLockHandler != null) {
      return _filterLockDirect('GET', '/api/v1/filter-lock');
    }
    final json = await _get('/api/v1/filter-lock');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> filterLockAction({
    required String action,
    String? currentPassword,
    String? newPassword,
  }) async {
    if (filterLockHandler != null) {
      return _filterLockDirect(
        'POST',
        '/api/v1/filter-lock',
        _filterLockActionBody(action, currentPassword, newPassword),
      );
    }
    final json = await _request(
      'POST',
      '/api/v1/filter-lock',
      body: _filterLockActionBody(action, currentPassword, newPassword),
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> filterLockFilters() async {
    if (filterLockHandler != null) {
      return _filterLockDirect('GET', '/api/v1/filter-lock/filters');
    }
    final json = await _get('/api/v1/filter-lock/filters');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> updateFilterLockFilters({
    required String categories,
    required String channels,
    required bool restrictionsActive,
  }) async {
    if (filterLockHandler != null) {
      return _filterLockDirect('PUT', '/api/v1/filter-lock/filters', {
        'filterCategoriesList': categories,
        'filterChannelsList': channels,
        'restrictionsActive': restrictionsActive,
      });
    }
    final json = await _request(
      'PUT',
      '/api/v1/filter-lock/filters',
      body: {
        'filterCategoriesList': categories,
        'filterChannelsList': channels,
        'restrictionsActive': restrictionsActive,
      },
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> _filterLockDirect(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final handler = filterLockHandler!;
    final response = await handler.call(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: const {'content-type': 'application/json'},
      ),
    );
    final text = await response.readAsString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<Map<String, dynamic>> startCacheReload({
    required List<String> accountIds,
    String failurePolicy = 'ask',
  }) async {
    if (cacheReloadHandler != null) {
      return _cacheReloadDirect('POST', '/api/v1/cache-reloads', {
        'accountIds': accountIds,
        'failurePolicy': failurePolicy,
      });
    }
    final json = await _request(
      'POST',
      '/api/v1/cache-reloads',
      body: {'accountIds': accountIds, 'failurePolicy': failurePolicy},
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<List<UiptvAccountSummary>> cacheReloadAccounts() async {
    if (cacheReloadHandler != null) {
      final result = await _cacheReloadDirect(
        'GET',
        '/api/v1/cache-reloads/accounts',
      );
      return (result['accounts'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                UiptvAccountSummary.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false);
    }
    final list = await _get('/api/v1/cache-reloads/accounts') as List<dynamic>;
    return list
        .whereType<Map>()
        .map(
          (item) =>
              UiptvAccountSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> cacheReloadJob(String jobId) async {
    if (cacheReloadHandler != null) {
      return _cacheReloadDirect(
        'GET',
        '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}',
      );
    }
    final json = await _get(
      '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}',
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> stopCacheReload(String jobId) async {
    if (cacheReloadHandler != null) {
      return _cacheReloadDirect(
        'POST',
        '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}/stop',
      );
    }
    final json = await _request(
      'POST',
      '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}/stop',
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> decideCacheReloadFailure({
    required String jobId,
    required String decision,
  }) async {
    if (cacheReloadHandler != null) {
      return _cacheReloadDirect(
        'POST',
        '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}/decision',
        {'decision': decision},
      );
    }
    final json = await _request(
      'POST',
      '/api/v1/cache-reloads/${Uri.encodeComponent(jobId)}/decision',
      body: {'decision': decision},
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> _cacheReloadDirect(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final response = await cacheReloadHandler!.call(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: const {'content-type': 'application/json'},
      ),
    );
    final text = await response.readAsString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
    if (path.endsWith('/accounts')) {
      return {'accounts': decoded};
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Map<String, dynamic> _filterLockActionBody(
    String action,
    String? currentPassword,
    String? newPassword,
  ) {
    final body = <String, dynamic>{'action': action};
    if (currentPassword != null) body['currentPassword'] = currentPassword;
    if (newPassword != null) body['newPassword'] = newPassword;
    return body;
  }

  Future<Map<String, dynamic>> about() async {
    if (diagnosticsHandler != null) {
      return Map<String, dynamic>.from(
        await _diagnosticsDirect('GET', '/api/v1/about') as Map,
      );
    }
    final json = await _get('/api/v1/about');
    return Map<String, dynamic>.from(json as Map);
  }

  Future<UiptvUpdateInfo> checkForUpdates({
    required String currentVersion,
  }) async {
    final request = Uri.https(
      'api.github.com',
      '/repos/xixogo5105/uiptv/releases/latest',
    );
    final response = await _httpClient
        .get(
          request,
          headers: {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
            'User-Agent': 'UIPTV/$currentVersion',
          },
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw UiptvApiException(
        response.statusCode,
        'Unable to retrieve the latest UIPTV release',
      );
    }
    final release = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    final rawVersion =
        (release['tag_name'] as String? ?? release['name'] as String? ?? '')
            .trim();
    final latestVersion = _normalizeVersion(
      rawVersion.isEmpty ? '0' : rawVersion,
    );
    final rawUrl = release['html_url'] as String? ?? '';
    final parsedUrl = Uri.tryParse(rawUrl);
    final url =
        parsedUrl != null &&
            parsedUrl.scheme == 'https' &&
            parsedUrl.host == 'github.com' &&
            parsedUrl.path.startsWith('/xixogo5105/uiptv/releases')
        ? parsedUrl.toString()
        : 'https://github.com/xixogo5105/uiptv/releases/latest';
    final name = release['name'] as String? ?? '';
    final description = (release['body'] as String? ?? '').trim();
    return UiptvUpdateInfo(
      version: latestVersion,
      url: url,
      description: description.isNotEmpty
          ? description
          : name.isNotEmpty
          ? name
          : latestVersion,
      isAvailable: isUpdateAvailable(currentVersion, latestVersion),
    );
  }

  static bool isUpdateAvailable(String currentVersion, String latestVersion) {
    try {
      final current = _versionParts(currentVersion);
      final latest = _versionParts(latestVersion);
      final length = current.length > latest.length
          ? current.length
          : latest.length;
      for (var index = 0; index < length; index++) {
        final currentPart = index < current.length ? current[index] : 0;
        final latestPart = index < latest.length ? latest[index] : 0;
        if (latestPart != currentPart) return latestPart > currentPart;
      }
    } on FormatException {
      return false;
    }
    return false;
  }

  static String _normalizeVersion(String value) => value
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .replaceFirst('-SNAPSHOT', '');

  static List<int> _versionParts(String value) =>
      _normalizeVersion(value)
          .split('.')
          .map((part) => int.parse(part))
          .toList(growable: false);

  Future<Uint8List> createBackupArchive() async {
    if (backupHandler != null) {
      final response = await backupHandler!.call(
        Request('GET', Uri.parse('http://localhost/api/v1/backups/current')),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.readAsString();
        final decoded = body.isEmpty ? null : jsonDecode(body);
        final message = decoded is Map ? '${decoded['error'] ?? body}' : body;
        throw UiptvApiException(response.statusCode, message);
      }
      final chunks = await response.read().fold<List<int>>(
        <int>[],
        (bytes, chunk) => bytes..addAll(chunk),
      );
      return Uint8List.fromList(chunks);
    }
    try {
      final response = await _httpClient
          .get(_requestUri('/api/v1/backups/current'), headers: _headers)
          .timeout(const Duration(minutes: 2));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _decodeResponse(response);
      }
      return response.bodyBytes;
    } on TimeoutException {
      throw UiptvApiException(0, 'The local UIPTV API request timed out');
    } on SocketException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    } on http.ClientException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    }
  }

  Future<Map<String, dynamic>> restoreBackupArchive(Uint8List archive) async {
    if (backupHandler != null) {
      final response = await backupHandler!.call(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/backups/current'),
          body: archive,
          headers: const {'content-type': 'application/zip'},
        ),
      );
      final body = await response.readAsString();
      final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = decoded is Map ? '${decoded['error'] ?? body}' : body;
        throw UiptvApiException(response.statusCode, message);
      }
      return Map<String, dynamic>.from(decoded as Map);
    }
    try {
      final request =
          http.Request('POST', _requestUri('/api/v1/backups/current'))
            ..headers.addAll({
              ..._headers,
              'Content-Type': 'application/zip',
              'Accept': 'application/json',
            })
            ..bodyBytes = archive;
      final streamed = await _httpClient
          .send(request)
          .timeout(const Duration(minutes: 2));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(minutes: 2));
      return Map<String, dynamic>.from(_decodeResponse(response) as Map);
    } on TimeoutException {
      throw UiptvApiException(0, 'The local UIPTV API request timed out');
    } on SocketException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    } on http.ClientException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    }
  }

  Future<List<String>> logs({bool web = false}) async {
    final response = diagnosticsHandler == null
        ? await _get(
            '/api/v1/logs',
            queryParameters: {if (web) 'source': 'web'},
          ) as Map
        : await _diagnosticsDirect(
            'GET',
            '/api/v1/logs',
            queryParameters: {if (web) 'source': 'web'},
          ) as Map;
    return (response['lines'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(growable: false);
  }

  Future<void> clearLogs({bool web = false}) async {
    if (diagnosticsHandler == null) {
      await _request(
        'DELETE',
        '/api/v1/logs',
        queryParameters: {if (web) 'source': 'web'},
      );
      return;
    }
    await _diagnosticsDirect(
      'DELETE',
      '/api/v1/logs',
      queryParameters: {if (web) 'source': 'web'},
    );
  }

  Future<dynamic> _diagnosticsDirect(
    String method,
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final response = await diagnosticsHandler!.call(
      Request(method, Uri.https('localhost', path, queryParameters)),
    );
    final text = await response.readAsString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
    return decoded;
  }

  Future<List<UiptvAccountSummary>> accounts() async {
    final store = accountStore;
    if (store != null) {
      return store
          .summaries()
          .map((item) => UiptvAccountSummary.fromJson(item))
          .toList(growable: false);
    }
    final list = await _get('/api/v1/accounts') as List<dynamic>;
    return list
        .whereType<Map>()
        .map(
          (item) =>
              UiptvAccountSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> accountDetails(String accountId) async {
    final store = accountStore;
    if (store != null) {
      final details = store.details(accountId);
      if (details == null) throw UiptvApiException(404, 'Account not found');
      return Map<String, dynamic>.from(details);
    }
    final json = await _get(
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}',
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> updateAccount(
    String accountId,
    Map<String, dynamic> account,
  ) async {
    final store = accountStore;
    if (store != null) {
      try {
        final details = store.update(accountId, account);
        if (details == null) throw UiptvApiException(404, 'Account not found');
        return Map<String, dynamic>.from(details);
      } on ArgumentError catch (error) {
        throw UiptvApiException(
          400,
          error.message?.toString() ?? 'Invalid account',
        );
      }
    }
    final json = await _request(
      'PUT',
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}',
      body: account,
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> createAccount(
    Map<String, dynamic> account,
  ) async {
    final store = accountStore;
    if (store != null) {
      try {
        final id = store.create(account);
        final details = store.details(id);
        if (details == null) {
          throw UiptvApiException(422, 'Unable to create account');
        }
        return Map<String, dynamic>.from(details);
      } on ArgumentError catch (error) {
        throw UiptvApiException(
          400,
          error.message?.toString() ?? 'Invalid account',
        );
      }
    }
    final json = await _request('POST', '/api/v1/accounts', body: account);
    return Map<String, dynamic>.from(json as Map);
  }

  Future<void> deleteAccount(String accountId) async {
    final store = accountStore;
    if (store != null) {
      if (!store.delete(accountId)) {
        throw UiptvApiException(404, 'Account not found');
      }
      return;
    }
    await _request(
      'DELETE',
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}',
    );
  }

  Future<Map<String, dynamic>> verifyAccountMacAddress({
    required String accountId,
    required String macAddress,
  }) async {
    if (macVerificationHandler != null) {
      final response = await macVerificationHandler!.call(
        Request(
          'POST',
          Uri.https(
            'localhost',
            '/api/v1/accounts/${Uri.encodeComponent(accountId)}/verify-mac',
          ),
          body: jsonEncode({'macAddress': macAddress}),
          headers: const {'content-type': 'application/json'},
        ),
        accountId,
      );
      final text = await response.readAsString();
      final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
        throw UiptvApiException(response.statusCode, message);
      }
      return Map<String, dynamic>.from(decoded as Map);
    }
    final json = await _request(
      'POST',
      '/api/v1/accounts/${Uri.encodeComponent(accountId)}/verify-mac',
      body: {'macAddress': macAddress},
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<Map<String, dynamic>> removeCachedCategories({
    required String accountId,
    required String mode,
    required List<String> categoryIds,
  }) async {
    final store = catalogStore;
    if (store != null) {
      try {
        final result = store.removeCachedCategories(
          accountId: accountId,
          mode: mode,
          categoryIds: categoryIds,
        );
        if (result == null) {
          throw UiptvApiException(404, 'Account not found');
        }
        return Map<String, dynamic>.from(result);
      } on ArgumentError catch (error) {
        throw UiptvApiException(
          400,
          error.message?.toString() ?? 'Invalid category removal request',
        );
      }
    }
    final json = await _request(
      'POST',
      '/api/v1/categories/remove',
      body: {'accountId': accountId, 'mode': mode, 'categoryIds': categoryIds},
    );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<List<UiptvCategorySummary>> categories({
    required String accountId,
    String mode = 'itv',
    String search = '',
  }) async {
    final store = catalogStore;
    if (store != null) {
      try {
        final cached = store.categories(
          accountId: accountId,
          mode: mode,
          search: search,
        );
        if (cached != null) {
          return cached
              .map(
                (item) => UiptvCategorySummary.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false);
        }
        final loader = uncachedCategoryLoader;
        if (loader != null) {
          final fetched = await loader.loadApi(
            accountId: accountId,
            mode: mode,
            search: search,
          );
          if (fetched != null) {
            return fetched
                .map(
                  (item) => UiptvCategorySummary.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList(growable: false);
          }
        }
      } on ArgumentError catch (error) {
        throw UiptvApiException(400, error.message.toString());
      }
    }
    final list = await _get(
      '/api/v1/categories',
      queryParameters: {
        'accountId': accountId,
        'mode': mode,
        if (search.isNotEmpty) 'search': search,
      },
    ) as List<dynamic>;
    return list
        .whereType<Map>()
        .map(
          (item) =>
              UiptvCategorySummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<UiptvChannelPage> channels({
    required String accountId,
    required String categoryDbId,
    String mode = 'itv',
    int page = 1,
    int pageSize = 100,
    int apiOffset = 0,
  }) async {
    final store = catalogStore;
    if (store != null) {
      try {
        final cached = store.cachedLiveChannels(
          accountId: accountId,
          categoryDatabaseId: categoryDbId,
          mode: mode,
          page: page,
          pageSize: pageSize,
        );
        if (cached != null) {
          final items = (cached['items']! as List)
              .whereType<Map>()
              .map(
                (item) => UiptvChannelSummary.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false);
          return UiptvChannelPage(
            items: items,
            nextPage: cached['nextPage']! as int,
            hasMore: cached['hasMore']! as bool,
            apiOffset: cached['apiOffset']! as int,
          );
        }
        final fetched = await uncachedCategoryLoader?.loadApiChannels(
          accountId: accountId,
          categoryId: categoryDbId,
          mode: mode,
          page: page,
          pageSize: pageSize,
          apiOffset: apiOffset,
        );
        if (fetched != null) {
          final items = (fetched['items']! as List)
              .whereType<Map>()
              .map(
                (item) => UiptvChannelSummary.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false);
          return UiptvChannelPage(
            items: items,
            nextPage: fetched['nextPage']! as int,
            hasMore: fetched['hasMore']! as bool,
            apiOffset: fetched['apiOffset']! as int,
          );
        }
      } on ArgumentError catch (error) {
        throw UiptvApiException(400, error.message.toString());
      }
    }
    final response = await _get(
      '/api/v1/channels',
      queryParameters: {
        'accountId': accountId,
        'categoryId': categoryDbId,
        'mode': mode,
        'page': '$page',
        'pageSize': '$pageSize',
        'apiOffset': '$apiOffset',
      },
    ) as Map;
    final list = response['items'] as List<dynamic>;
    return UiptvChannelPage(
      items: list
          .whereType<Map>()
          .map(
            (item) =>
                UiptvChannelSummary.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      nextPage: response['nextPage'] as int? ?? page + 1,
      hasMore: response['hasMore'] as bool? ?? false,
      apiOffset: response['apiOffset'] as int? ?? apiOffset,
    );
  }

  Future<Map<String, dynamic>> resolveLivePlayback({
    required String accountId,
    required String categoryDbId,
    required String channelDbId,
    String mode = 'itv',
  }) async {
    final query = {
      'mode': mode,
      'accountId': accountId,
      'categoryId': categoryDbId,
      'channelId': channelDbId,
      'output': 'native',
    };
    final result = playerService == null
        ? await _get('/api/v1/player', queryParameters: query)
        : await _playerDirect(query);
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> playerGuide({
    String? accountId,
    String? categoryId,
    String? channelId,
    String? bookmarkId,
  }) async {
    final epg = epgService;
    if (epg != null) {
      final response = await epg.playerResponse(
        accountId: accountId,
        categoryId: categoryId,
        channelId: channelId,
        bookmarkId: bookmarkId,
      );
      return Map<String, dynamic>.from(
        jsonDecode(await response.readAsString()) as Map,
      );
    }
    final queryParameters = <String, String>{};
    void addIfPresent(String key, String? value) {
      if (value != null) queryParameters[key] = value;
    }

    addIfPresent('accountId', accountId);
    addIfPresent('categoryId', categoryId);
    addIfPresent('channelId', channelId);
    addIfPresent('bookmarkId', bookmarkId);
    final result = await _get(
      '/api/v1/epg/player',
      queryParameters: queryParameters,
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<List<UiptvBookmarkCategory>> bookmarkCategories() async {
    final localStore = bookmarkCategoryStore;
    if (localStore != null) {
      return localStore
          .list()
          .map(
            (item) =>
                UiptvBookmarkCategory.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false);
    }
    final list = await _get('/api/v1/bookmark-categories') as List<dynamic>;
    return list
        .whereType<Map>()
        .map(
          (item) =>
              UiptvBookmarkCategory.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<Map<String, String>> translations(Iterable<String> keys) async {
    final result = const DesktopApiV1GatewayHttpHandler().handle(
      method: 'GET',
      requestTarget: Uri(
        path: '/api/v1/translations',
        queryParameters: {'keys': keys.join(',')},
      ).toString(),
    );
    final decoded = jsonDecode(result.body);
    if (result.statusCode < 200 || result.statusCode >= 300) {
      final message = decoded is Map
          ? decoded['error']?.toString() ?? 'Request failed'
          : 'Request failed';
      throw UiptvApiException(result.statusCode, message);
    }
    final response = decoded as Map;
    return response.map(
      (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
    );
  }

  Future<void> addBookmarkCategory(String name) async {
    final localStore = bookmarkCategoryStore;
    if (localStore != null) {
      final normalized = name.trim();
      if (normalized.isEmpty) {
        throw UiptvApiException(400, 'name is required');
      }
      localStore.add(normalized);
      return;
    }
    await _request('POST', '/api/v1/bookmark-categories', body: {'name': name});
  }

  Future<void> deleteBookmarkCategory(String categoryId) async {
    final localStore = bookmarkCategoryStore;
    if (localStore != null) {
      if (categoryId.trim().isEmpty) {
        throw UiptvApiException(400, 'categoryId is required');
      }
      if (!localStore.remove(categoryId)) {
        throw UiptvApiException(404, 'Bookmark category not found');
      }
      return;
    }
    await _request(
      'DELETE',
      '/api/v1/bookmark-categories',
      queryParameters: {'categoryId': categoryId},
    );
  }

  Future<UiptvAccountImportResult> importAccounts({
    required String sourceType,
    required String data,
    bool groupAccounts = true,
    bool convertM3uToXtreme = true,
    bool startVerificationAfterParsing = true,
  }) async {
    final body = <String, Object?>{
      'sourceType': sourceType,
      'data': data,
      'groupAccounts': groupAccounts,
      'convertM3uToXtreme': convertM3uToXtreme,
      'startVerificationAfterParsing': startVerificationAfterParsing,
    };
    final importHandler = accountImportHandler;
    final Map response;
    if (importHandler != null) {
      final result = await importHandler.call(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/accounts/import'),
          body: jsonEncode(body),
          headers: const {'content-type': 'application/json'},
        ),
      );
      final raw = await result.readAsString();
      final decoded = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw);
      if (result.statusCode < 200 || result.statusCode >= 300) {
        final message = decoded is Map ? '${decoded['error'] ?? raw}' : raw;
        throw UiptvApiException(result.statusCode, message);
      }
      response = decoded as Map;
    } else {
      response =
          await _request('POST', '/api/v1/accounts/import', body: body) as Map;
    }
    final items = response['items'] as List<dynamic>? ?? const [];
    final accounts = items
        .whereType<Map>()
        .map(
          (item) =>
              UiptvAccountSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
    final verificationAccountIds =
        (response['verificationAccountIds'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false);
    return UiptvAccountImportResult(
      accounts: accounts,
      verificationAccountIds: verificationAccountIds,
    );
  }

  Future<List<UiptvBookmarkSummary>> bookmarks({
    int offset = 0,
    int limit = 100,
    String? categoryId,
  }) async {
    final localStore = bookmarkStore;
    if (localStore != null) {
      if (offset < 0 || limit < 1 || limit > 200) {
        throw UiptvApiException(
          400,
          'offset must be non-negative and limit must be 1-200',
        );
      }
      return localStore
          .page(offset: offset, limit: limit, categoryId: categoryId)
          .take(limit)
          .map(UiptvBookmarkSummary.fromJson)
          .toList(growable: false);
    }
    final response = await _get(
      '/api/v1/bookmarks',
      queryParameters: {
        'offset': '$offset',
        'limit': '$limit',
        if (categoryId != null && categoryId.isNotEmpty)
          'categoryId': categoryId,
      },
    ) as Map;
    final items = response['items'] as List<dynamic>;
    return items
        .whereType<Map>()
        .map(
          (item) =>
              UiptvBookmarkSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<List<UiptvBookmarkSummary>> allBookmarks({
    String? categoryId,
    int pageSize = 200,
  }) async {
    if (pageSize < 1 || pageSize > 200) {
      throw ArgumentError.value(
        pageSize,
        'pageSize',
        'must be between 1 and 200',
      );
    }
    final localStore = bookmarkStore;
    if (localStore != null) {
      final result = <UiptvBookmarkSummary>[];
      var offset = 0;
      while (true) {
        final page = localStore.page(
          offset: offset,
          limit: pageSize,
          categoryId: categoryId,
        );
        final hasMore = page.length > pageSize;
        final items = page
            .take(pageSize)
            .map(UiptvBookmarkSummary.fromJson)
            .toList(growable: false);
        result.addAll(items);
        if (!hasMore) break;
        if (items.isEmpty || offset + items.length <= offset) {
          throw UiptvApiException(
            502,
            'The favourites response did not advance pagination',
          );
        }
        offset += items.length;
      }
      return result;
    }
    final result = <UiptvBookmarkSummary>[];
    var offset = 0;
    var hasMore = true;
    while (hasMore) {
      final response = await _get(
        '/api/v1/bookmarks',
        queryParameters: {
          'offset': '$offset',
          'limit': '$pageSize',
          if (categoryId != null && categoryId.isNotEmpty)
            'categoryId': categoryId,
        },
      ) as Map;
      final items = (response['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                UiptvBookmarkSummary.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false);
      result.addAll(items);
      hasMore = response['hasMore'] as bool? ?? false;
      final nextOffset = offset + items.length;
      if (hasMore && (items.isEmpty || nextOffset <= offset)) {
        throw UiptvApiException(
          502,
          'The favourites response did not advance pagination',
        );
      }
      offset = nextOffset;
    }
    return result;
  }

  Future<List<UiptvBookmarkSummary>> recentBookmarks() async {
    final localStore = recentBookmarkStore;
    if (localStore != null) {
      return localStore.list().map(UiptvBookmarkSummary.fromJson).toList();
    }
    final response = await _get('/api/v1/bookmarks/recent') as Map;
    final items = response['items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map>()
        .map(
          (item) =>
              UiptvBookmarkSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<void> clearRecentBookmarks() async {
    final localStore = recentBookmarkStore;
    if (localStore != null) {
      localStore.clear();
      return;
    }
    await _request('DELETE', '/api/v1/bookmarks/recent');
  }

  Future<void> removeRecentBookmark(String bookmarkDbId) async {
    final localStore = recentBookmarkStore;
    if (localStore != null) {
      if (!localStore.remove(bookmarkDbId)) {
        throw UiptvApiException(404, 'Recent item not found');
      }
      return;
    }
    await _request(
      'DELETE',
      '/api/v1/bookmarks/recent',
      queryParameters: {'bookmarkId': bookmarkDbId},
    );
  }

  Future<void> moveBookmarkToCategory({
    required String bookmarkDbId,
    required String categoryId,
  }) async {
    final localStore = bookmarkStore;
    if (localStore != null) {
      if (!localStore.moveToCategory(bookmarkDbId, categoryId)) {
        throw UiptvApiException(404, 'Bookmark or category not found');
      }
      return;
    }
    await _request(
      'PATCH',
      '/api/v1/bookmarks',
      body: {'bookmarkId': bookmarkDbId, 'categoryId': categoryId},
    );
  }

  Future<Map<String, dynamic>> resolveBookmarkPlayback(
    String bookmarkDbId,
  ) async {
    final result = await _get(
      '/api/v1/player',
      queryParameters: {'bookmarkId': bookmarkDbId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> deleteBookmark(String bookmarkDbId) async {
    final localStore = bookmarkStore;
    if (localStore != null) {
      if (!localStore.delete(bookmarkDbId)) {
        throw UiptvApiException(404, 'Favourite not found');
      }
      return;
    }
    await _request(
      'DELETE',
      '/api/v1/bookmarks',
      queryParameters: {'bookmarkId': bookmarkDbId},
    );
  }

  Future<String> addLiveBookmark({
    required String accountDbId,
    required String categoryDbId,
    required String channelDbId,
    String? bookmarkCategoryId,
  }) async {
    final localStore = bookmarkStore;
    if (localStore != null) {
      final saved = localStore.addCachedLiveChannel(
        accountId: accountDbId,
        categoryDbId: categoryDbId,
        channelDbId: channelDbId,
        bookmarkCategoryId: bookmarkCategoryId ?? '',
      );
      if (saved == null) {
        throw UiptvApiException(
          404,
          'Cached live channel not found for this account and category',
        );
      }
      return '${saved['bookmarkId'] ?? ''}';
    }
    final response = await _request(
      'POST',
      '/api/v1/bookmarks',
      body: {
        'accountId': accountDbId,
        'categoryId': categoryDbId,
        'channelId': channelDbId,
        ...?bookmarkCategoryId == null
            ? null
            : {'bookmarkCategoryId': bookmarkCategoryId},
      },
    ) as Map;
    return response['bookmarkId'] as String? ?? '';
  }

  Future<UiptvWatchingNowSnapshot> watchingNow({
    int offset = 0,
    String search = '',
  }) async {
    final queryParameters = {
      'offset': '$offset',
      'limit': '100',
      if (search.isNotEmpty) 'search': search,
    };
    final response = watchingNowHandler == null
        ? await _get('/api/v1/watching-now', queryParameters: queryParameters)
              as Map
        : await _watchingNowDirect(
            'GET',
            '/api/v1/watching-now',
            queryParameters: queryParameters,
          );
    final entries = <UiptvWatchingNowEntry>[];
    for (final item in (response['series'] as List<dynamic>? ?? const [])) {
      if (item is Map) {
        final row = Map<String, dynamic>.from(item);
        final season = (row['season'] as String? ?? '').trim();
        final episodeNum = row['episodeNum'] as int? ?? 0;
        entries.add(
          UiptvWatchingNowEntry(
            isSeries: true,
            playbackId: row['playbackId'] as String? ?? '',
            accountName: row['accountName'] as String? ?? '',
            title: row['seriesTitle'] as String? ?? '',
            image: row['seriesPoster'] as String? ?? '',
            season: season,
            details: [
              row['episodeName'] as String? ?? '',
              if (season.isNotEmpty) 'S$season',
              if (episodeNum > 0) 'E$episodeNum',
            ].where((value) => value.isNotEmpty).join(' · '),
            updatedAt: row['updatedAt'] as int? ?? 0,
          ),
        );
      }
    }
    for (final item in (response['vod'] as List<dynamic>? ?? const [])) {
      if (item is Map) {
        final row = Map<String, dynamic>.from(item);
        final details = [
          row['releaseDate'] as String? ?? '',
          row['duration'] as String? ?? '',
          row['rating'] as String? ?? '',
        ].where((value) => value.isNotEmpty).join(' · ');
        entries.add(
          UiptvWatchingNowEntry(
            isSeries: false,
            playbackId: row['playbackId'] as String? ?? '',
            accountName: row['accountName'] as String? ?? '',
            title: row['vodName'] as String? ?? '',
            image: row['vodLogo'] as String? ?? '',
            season: '',
            details: details.isNotEmpty
                ? details
                : row['plot'] as String? ?? '',
            updatedAt: row['updatedAt'] as int? ?? 0,
          ),
        );
      }
    }
    entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return UiptvWatchingNowSnapshot(
      entries: entries,
      offset: response['offset'] as int? ?? offset,
      hasMoreSeries: response['hasMoreSeries'] as bool? ?? false,
      hasMoreVod: response['hasMoreVod'] as bool? ?? false,
    );
  }

  Future<Map<String, dynamic>> remoteSyncStatus({bool incoming = false}) async {
    final service = remoteSyncService;
    if (service != null) {
      return Map<String, dynamic>.from(service.status(showIncoming: incoming));
    }
    return Map<String, dynamic>.from(
      await _get(
        '/api/v1/remote-sync',
        queryParameters: {if (incoming) 'view': 'incoming'},
      ) as Map,
    );
  }

  Future<Map<String, dynamic>> remoteSyncAction(
    Map<String, dynamic> action,
  ) async {
    final service = remoteSyncService;
    if (service != null) {
      return Map<String, dynamic>.from(await service.performAction(action));
    }
    return Map<String, dynamic>.from(
      await _request('POST', '/api/v1/remote-sync', body: action) as Map,
    );
  }

  Future<Map<String, dynamic>> trustRemoteSyncCertificate({
    required String host,
    required int port,
    required String fingerprint,
  }) => remoteSyncAction({
    'action': 'trust-certificate',
    'host': host,
    'port': port,
    'fingerprint': fingerprint,
  });

  Future<Map<String, dynamic>> removeRemoteSyncCertificatePin({
    required String host,
    required int port,
  }) => remoteSyncAction({
    'action': 'remove-certificate-pin',
    'host': host,
    'port': port,
  });

  Future<Map<String, dynamic>> publication() async {
    final store = publicationStore;
    if (store != null) return Map<String, dynamic>.from(store.read());
    return Map<String, dynamic>.from(await _get('/api/v1/publication') as Map);
  }

  Future<List<Map<String, dynamic>>> publicationPlaylist(
    String accountId,
  ) async {
    final store = publicationStore;
    if (store != null) {
      final result = store.playlist(accountId);
      if (result == null) {
        throw UiptvApiException(404, 'Publication playlist unavailable');
      }
      return result.map(Map<String, dynamic>.from).toList(growable: false);
    }
    final rows = await _get(
      '/api/v1/publication',
      queryParameters: {'accountId': accountId},
    ) as List;
    return rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<void> savePublication(Map<String, dynamic> selection) async {
    final store = publicationStore;
    if (store != null) {
      final status = store.save(Map<String, Object?>.from(selection));
      if (status != 200) {
        throw UiptvApiException(400, 'Invalid publication selections');
      }
      return;
    }
    await _request('PUT', '/api/v1/publication', body: selection);
  }

  Future<void> clearCache({String? accountId}) async {
    if (cacheClearHandler != null) {
      await _cacheClearDirect(
        '/api/v1/cache',
        queryParameters: {'accountId': ?accountId},
      );
      return;
    }
    await _request(
      'DELETE',
      '/api/v1/cache',
      queryParameters: {'accountId': ?accountId},
    );
  }

  Future<void> clearWatchingNow() async {
    if (cacheClearHandler != null) {
      await _cacheClearDirect('/api/v1/watching-now/history');
      return;
    }
    await _request('DELETE', '/api/v1/watching-now/history');
  }

  Future<void> _cacheClearDirect(
    String path, {
    Map<String, String?> queryParameters = const {},
  }) async {
    final uri = Uri(
      path: path,
      queryParameters: {
        for (final entry in queryParameters.entries)
          if (entry.value != null) entry.key: entry.value!,
      },
    );
    final response = cacheClearHandler!.call(
      Request(
        'DELETE',
        Uri.parse('http://localhost')
            .replace(path: uri.path, queryParameters: uri.queryParameters),
      ),
    );
    final text = await response.readAsString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final decoded = text.isEmpty ? null : jsonDecode(text);
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
  }

  Future<List<UiptvWatchingNowEpisode>> watchingNowEpisodes(
    String playbackId, {
    void Function(List<UiptvWatchingNowEpisode> batch)? onBatch,
    bool reload = false,
  }) async {
    final episodes = <UiptvWatchingNowEpisode>[];
    var offset = 0;
    var hasMore = true;
    while (hasMore) {
      final queryParameters = {
        'playbackId': playbackId,
        'offset': '$offset',
        'limit': '200',
      };
      final response = watchingNowHandler == null
          ? await _request(
              reload ? 'POST' : 'GET',
              '/api/v1/watching-now/episodes',
              queryParameters: queryParameters,
            ) as Map
          : await _watchingNowDirect(
              reload ? 'POST' : 'GET',
              '/api/v1/watching-now/episodes',
              queryParameters: queryParameters,
            );
      final items = (response['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(
            (item) => UiptvWatchingNowEpisode.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false);
      episodes.addAll(items);
      if (items.isNotEmpty) onBatch?.call(items);
      hasMore = response['hasMore'] as bool? ?? false;
      final nextOffset =
          response['nextOffset'] as int? ?? offset + items.length;
      if (hasMore && nextOffset <= offset) {
        throw UiptvApiException(
          502,
          'The Watching Now episode response did not advance pagination',
        );
      }
      offset = nextOffset;
    }
    return episodes;
  }

  Future<Map<String, dynamic>> watchingNowDetails(String playbackId) async {
    final json = watchingNowHandler == null
        ? await _get(
            '/api/v1/watching-now/details',
            queryParameters: {'playbackId': playbackId},
          )
        : await _watchingNowDirect(
            'GET',
            '/api/v1/watching-now/details',
            queryParameters: {'playbackId': playbackId},
          );
    return Map<String, dynamic>.from(json as Map);
  }

  Future<void> removeWatchingNow(String playbackId) async {
    if (watchingNowHandler != null) {
      await _watchingNowDirect(
        'DELETE',
        '/api/v1/watching-now',
        queryParameters: {'playbackId': playbackId},
      );
    } else {
      await _request(
        'DELETE',
        '/api/v1/watching-now',
        queryParameters: {'playbackId': playbackId},
      );
    }
  }

  Future<void> updateWatchingNowAction({
    required String playbackId,
    required bool save,
  }) async {
    if (watchingNowHandler != null) {
      await _watchingNowDirect(
        'POST',
        '/api/v1/watching-now/action',
        body: {'playbackId': playbackId, 'action': save ? 'save' : 'remove'},
      );
    } else {
      await _request(
        'POST',
        '/api/v1/watching-now/action',
        body: {'playbackId': playbackId, 'action': save ? 'save' : 'remove'},
      );
    }
  }

  Future<Map<String, dynamic>> _watchingNowDirect(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Map<String, Object?>? body,
  }) async {
    final uri = Uri.https('localhost', path, queryParameters);
    final response = await watchingNowHandler!.call(
      Request(
        method,
        uri,
        body: body == null ? null : jsonEncode(body),
        headers: body == null
            ? const {}
            : const {'content-type': 'application/json'},
      ),
    );
    final text = await response.readAsString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<
    ({
      String url,
      String firstEpisodePlaybackId,
      String firstEpisodeTitle,
      String firstEpisodeNumber,
    })
  >
  createBingeWatchPlaylist({
    required String playbackId,
    required String season,
  }) async {
    final response = await _request(
      'POST',
      '/api/v1/series/binge-watch',
      body: {'playbackId': playbackId, 'season': season},
    ) as Map;
    return (
      url: response['playlistUrl'] as String? ?? '',
      firstEpisodePlaybackId:
          response['firstEpisodePlaybackId'] as String? ?? '',
      firstEpisodeTitle: response['firstEpisodeTitle'] as String? ?? '',
      firstEpisodeNumber: response['firstEpisodeNumber'] as String? ?? '',
    );
  }

  Future<Map<String, dynamic>> resolveWatchingNowPlayback(
    String playbackId, {
    required String mode,
  }) async {
    final query = {
      'watchingNowId': playbackId,
      'mode': mode,
      'output': 'native',
    };
    final result = playerService == null
        ? await _get('/api/v1/player', queryParameters: query)
        : await _playerDirect(query);
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> _playerDirect(
    Map<String, String> queryParameters,
  ) async {
    final response = await playerService!.handle(
      Request('GET', Uri.https('localhost', '/api/v1/player', queryParameters)),
    );
    final text = await response.readAsString();
    final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? '${decoded['error'] ?? text}' : text;
      throw UiptvApiException(response.statusCode, message);
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<dynamic> _get(String path, {Map<String, String>? queryParameters}) =>
      _request('GET', path, queryParameters: queryParameters);

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Object? body,
  }) async {
    try {
      final headers = {
        ..._headers,
        if (body != null) 'Content-Type': 'application/json',
      };
      final handler = inProcessHandler;
      if (handler != null) {
        final requestUri = Uri.parse('http://localhost$path')
            .replace(queryParameters: queryParameters);
        final response = await Future<Response>.sync(
          () => handler(
            Request(
              method,
              requestUri,
              body: body == null ? null : jsonEncode(body),
              headers: headers,
            ),
          ),
        ).timeout(const Duration(seconds: 45));
        if (response.statusCode == 204) return null;
        final text = await response.readAsString();
        return _decodeResponse(
          http.Response(text, response.statusCode, headers: response.headers),
        );
      }

      final requestUri = _requestUri(path, queryParameters: queryParameters);
      final request = switch (method) {
        'DELETE' => _httpClient.delete(requestUri, headers: headers),
        'PUT' => _httpClient.put(
          requestUri,
          headers: headers,
          body: jsonEncode(body),
        ),
        'POST' => _httpClient.post(
          requestUri,
          headers: headers,
          body: jsonEncode(body),
        ),
        'PATCH' => _httpClient.patch(
          requestUri,
          headers: headers,
          body: jsonEncode(body),
        ),
        _ => _httpClient.get(requestUri, headers: headers),
      };
      final response = await request.timeout(const Duration(seconds: 45));
      if (response.statusCode == 204) {
        return null;
      }
      return _decodeResponse(response);
    } on TimeoutException {
      throw UiptvApiException(0, 'The local UIPTV API request timed out');
    } on SocketException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    } on http.ClientException {
      throw UiptvApiException(0, 'Unable to connect to the local UIPTV API');
    }
  }

  Uri _requestUri(String path, {Map<String, String>? queryParameters}) {
    final uri = Uri.tryParse(_baseUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw UiptvApiException(
        0,
        'Local API address is not configured. Start UIPTV with the Flutter desktop launcher.',
      );
    }
    final address = InternetAddress.tryParse(uri.host);
    if (!(address?.isLoopback ?? false)) {
      throw UiptvApiException(
        0,
        'The UIPTV API address must use a loopback host',
      );
    }
    if (bearerToken.isEmpty) {
      throw UiptvApiException(
        0,
        'Local API authentication is missing. Start UIPTV with the Flutter desktop launcher.',
      );
    }
    return Uri.parse('$_baseUrl$path')
        .replace(queryParameters: queryParameters);
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (bearerToken.isNotEmpty) 'Authorization': 'Bearer $bearerToken',
  };

  dynamic _decodeResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Request failed';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['error'] is String) {
          message = decoded['error'] as String;
        }
      } on FormatException {
        message = response.body.isEmpty ? message : response.body;
      }
      throw UiptvApiException(response.statusCode, message);
    }
    return jsonDecode(response.body);
  }
}
