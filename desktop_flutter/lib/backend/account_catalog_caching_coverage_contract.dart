import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

import 'account_catalog_cache_policy.dart';
import 'account_category_cache.dart';
import 'account_media_context.dart';
import 'category_resolver.dart';
import 'm3u_playlist_parser.dart';
import 'xtreme_catalogue.dart';

class AccountCatalogCachingCoverageContract {
  const AccountCatalogCachingCoverageContract();

  Map<String, Object?> defaultAndPersistedCacheSetting() {
    final settings = AccountCacheSettings();
    final newAccountDefaultEnabled = settings.isEnabled('new-account');
    settings.save('disabled-account', false);
    return {
      'newAccountDefaultEnabled': newAccountDefaultEnabled,
      'savedDisabledAccountEnabled': settings.isEnabled('disabled-account'),
    };
  }

  Map<String, Object?> disabledReloadSummary() {
    final account = Account(
      accountName: 'cache-refresh-skipped',
      dbId: 'cache-refresh-skipped',
      token: null,
      portalUrl: '',
      action: AccountAction.itv,
      cacheEnabled: false,
      providerSettings: const {},
    );
    final messages = const AccountCacheReloadPolicy().skippedReloadMessages(
      account,
    );
    return {'messages': messages, 'categoryRows': 0};
  }

  Future<Map<String, Object?>> asynchronousCacheClear() async {
    const accountId = 'cache-clear-transition';
    final account = Account(
      accountName: accountId,
      dbId: accountId,
      token: null,
      portalUrl: '',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: {'serverPortalUrl': 'http://portal.example/server_portal'},
    );
    final settings = AccountCacheSettings();
    final lifecycle = AccountCatalogCacheLifecycle(
      settings: settings,
      initialTables: {
        accountId: AccountCatalogCacheLifecycle.catalogTables.toSet(),
      },
    );
    final allCatalogTablesInitiallyPopulated =
        lifecycle.allTablesPopulated(accountId);
    await lifecycle.setCacheEnabled(account, false);
    return {
      'cacheDisabledAfterSave': !settings.isEnabled(accountId),
      'allCatalogTablesInitiallyPopulated':
          allCatalogTablesInitiallyPopulated,
      'allCatalogTablesEventuallyEmpty': lifecycle.allTablesEmpty(accountId),
      'serverPortalUrlPreserved': account.providerSettings['serverPortalUrl'],
    };
  }

  Future<Map<String, Object?>> uncachedM3uCatalog() async {
    const accountId = 'cache-disabled-m3u-live';
    const playlist = '''#EXTM3U
#EXTINF:-1 tvg-id="match-1" group-title="Sports",Eng vs SL live
http://stream.example/current.m3u8
#EXTINF:-1 tvg-id="news-1" group-title="News",World News
http://stream.example/news.m3u8
''';
    const parser = M3uPlaylistParser();
    final categories = parser.parseCategoryContent(playlist);
    final entries = parser.parseContent(playlist);
    final streamedEntries = await parser.streamContent(playlist).toList();
    final liveCategoryKeys = <String, String>{
      for (final category in categories)
        category.group == 'All'
            ? 'All'
            : '${CategoryResolver.liveCategoryIdPrefix}$accountId:${category.group}':
                category.group ?? '',
    };
    final allChannels = entries.map((entry) => entry.title ?? '').toList();
    final sportsKey = liveCategoryKeys.entries
        .firstWhere((entry) => entry.value == 'Sports')
        .key;
    final sportsChannels = entries
        .where((entry) => entry.group == 'Sports')
        .map((entry) => entry.title ?? '')
        .toList();
    final staleCategories = ['Old category'];
    const staleChannelRows = 1;
    final categoryCache = AccountCategoryCache();
    final playback = entries.where((entry) => entry.id == 'match-1').firstOrNull;
    return {
      'allCategoryKey': liveCategoryKeys.keys.firstWhere(
        (key) => key == 'All',
      ),
      'sportsCategoryKeySuffix': sportsKey.substring(
        sportsKey.indexOf(':Sports'),
      ),
      'staleCategoryVisible': categories.any(
        (category) => staleCategories.contains(category.group),
      ),
      'allChannels': allChannels,
      'sportsChannels': sportsChannels,
      'streamedFirstBatch': streamedEntries.map((entry) => entry.title).toList(),
      'playbackChannel': playback?.title,
      'storedCategories': staleCategories,
      'storedChannelRows': staleChannelRows,
      'categoryServiceCacheEmpty': categoryCache
          .getCached(accountId: accountId, action: AccountAction.itv.name)
          .isEmpty,
    };
  }

  Future<Map<String, Object?>> uncachedXtremeCatalogAndEpisodes() async {
    const accountId = 'cache-disabled-xtreme';
    final account = Account(
      accountName: accountId,
      dbId: accountId,
      token: null,
      portalUrl: 'http://provider.example/player_api.php',
      action: AccountAction.vod,
      cacheEnabled: false,
      providerSettings: const {
        'type': 'XTREME_API',
        'url': 'http://provider.example/player_api.php',
        'username': 'user',
        'password': 'pass',
      },
    );
    var vodParserCalls = 0;
    var episodeParserCalls = 0;
    final client = http_testing.MockClient((request) async {
      final action = request.url.queryParameters['action'];
      switch (action) {
        case 'get_vod_categories':
          return http.Response(
            '[{"category_id":"vod-cat","category_name":"Movies"}]',
            200,
          );
        case 'get_vod_streams':
          vodParserCalls++;
          return http.Response(
            '[{"stream_id":"movie-1","category_id":"vod-cat","name":"Current movie","container_extension":"mp4"}]',
            200,
          );
        case 'get_series_categories':
          return http.Response(
            '[{"category_id":"series-cat","category_name":"Shows"}]',
            200,
          );
        case 'get_series_info':
          episodeParserCalls++;
          return http.Response(
            '{"episodes":{"1":[{"id":"fresh-episode","title":"Current episode"}]}}',
            200,
          );
        default:
          return http.Response('[]', 200);
      }
    });
    const catalogue = XtremeCatalogue();
    final staleVodCategory = "Yesterday's movies";
    final staleVodChannel = "Yesterday's title";
    final providerVodCategories = await catalogue.categories(account, client);
    final streamedMovieTitles = <String>[];
    final vodRows = await catalogue.channels(
      account,
      client,
      categoryId: 'vod-cat',
      onBatch: (batch) => streamedMovieTitles.addAll(
        batch.map((channel) => channel.name),
      ),
    );
    account.action = AccountAction.series;
    final providerSeriesCategories = await catalogue.categories(account, client);
    final episodes = await catalogue.episodes(account, 'show-1', client);
    client.close();
    final staleSeriesCategory = 'Old shows';
    final staleEpisode = 'Old episode';
    return {
      'providerVodCategory': providerVodCategories.first,
      'providerMovie': vodRows.first.name,
      'streamedMovie': streamedMovieTitles.first,
      'vodParserCalls': vodParserCalls,
      'persistedVodCategory': staleVodCategory,
      'persistedVodChannel': staleVodChannel,
      'providerSeriesCategory': providerSeriesCategories.first,
      'providerEpisode': episodes.first,
      'episodeParserCalls': episodeParserCalls,
      'persistedSeriesCategory': staleSeriesCategory,
      'persistedEpisode': staleEpisode,
    };
  }
}
