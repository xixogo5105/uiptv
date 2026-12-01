import 'dart:async';

import 'desktop_cache_reload_job_manager.dart';
import 'desktop_m3u_cache_reload_service.dart';
import 'desktop_xtreme_cache_reload_service.dart';
import 'desktop_stalker_cache_reload_service.dart';

/// Connects provider-specific production reloaders to the asynchronous job
/// manager. Unsupported provider types fail explicitly instead of completing
/// as if their cache had been refreshed.
class DesktopProviderCacheReloadAdapter implements ReloadCacheService {
  const DesktopProviderCacheReloadAdapter({
    required this.m3u,
    required this.xtreme,
    required this.stalker,
  });

  final DesktopM3uCacheReloadService m3u;
  final DesktopXtremeCacheReloadService xtreme;
  final DesktopStalkerCacheReloadService stalker;

  void close() {
    xtreme.close();
    stalker.close();
  }

  @override
  Future<void> reloadCacheWithPhases(
    ReloadAccount account,
    FutureOr<void> Function(String message) log,
  ) async {
    switch (account.type) {
      case 'M3U8_LOCAL':
      case 'M3U8_URL':
        await m3u
            .reload(account.dbId)
            .then((count) => log('Found Channels $count'));
      case 'XTREME_API':
        await xtreme.reload(account.dbId, log: log);
      case 'STALKER_PORTAL':
        await stalker.reload(account.dbId, log: log);
      default:
        throw UnsupportedError(
          'Cache reload is not connected for ${account.type}',
        );
    }
  }
}
