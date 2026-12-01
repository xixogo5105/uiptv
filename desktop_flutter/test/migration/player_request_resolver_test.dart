import 'package:desktop_flutter/backend/player_request_resolver.dart';
import 'package:test/test.dart';

void main() {
  const resolver = PlayerRequestResolver();

  test('resolveBookmarkChannel_prefersSeriesSnapshot', () {
    const bookmark = ResolverBookmark(
      accountName: 'acc',
      channelId: 'series-1',
      channelName: 'Series One',
      command: 'cmd',
      portalUrl: 'http://portal',
      categoryId: 'cat-1',
      seriesJson: '{"id":"ep-1","title":"Episode One","cmd":"http://stream/ep1.mkv","info":{"movieImage":"http://poster/ep.png"}}',
    );

    final channel = resolver.resolveBookmarkChannel(bookmark);

    expect(channel, isNotNull);
    expect(channel!.channelId, 'ep-1');
    expect(channel.name, 'Episode One');
    expect(channel.command, 'http://stream/ep1.mkv');
    expect(channel.logo, 'http://poster/ep.png');
  });

  test('mergeRequestChannel_fillsMissingFields', () {
    const base = ResolverChannel(channelId: 'ch-1');
    const request = ResolverChannel(
      name: 'Channel One',
      logo: 'http://logo.png',
      command: 'http://stream.m3u8',
      drmType: 'widevine',
      drmLicenseUrl: 'http://license',
      manifestType: 'hls',
    );

    final merged = resolver.mergeRequestChannel(base, request)!;

    expect(merged.name, 'Channel One');
    expect(merged.logo, 'http://logo.png');
    expect(merged.command, 'http://stream.m3u8');
    expect(merged.drmType, 'widevine');
    expect(merged.drmLicenseUrl, 'http://license');
    expect(merged.manifestType, 'hls');
  });

  test(
    'resolveBookmarkChannel_fallsBackThroughChannelVodAndLegacySnapshots',
    () {
      const channelBookmark = ResolverBookmark(
        accountName: 'acc',
        channelId: 'ch-1',
        channelName: 'Legacy',
        command: 'http%3A%2F%2Fencoded',
        portalUrl: 'http://portal',
        categoryId: 'cat',
        channelJson: '{"channelId":"ch-1","name":"Channel Snapshot"}',
      );
      const vodBookmark = ResolverBookmark(
        accountName: 'acc',
        channelId: 'vod-1',
        channelName: 'Legacy',
        command: 'http%3A%2F%2Fencoded',
        portalUrl: 'http://portal',
        categoryId: 'cat',
        vodJson: '{"channelId":"vod-1","name":"VOD Snapshot"}',
      );
      const legacyBookmark = ResolverBookmark(
        accountName: 'acc',
        channelId: 'legacy-1',
        channelName: 'Legacy Name',
        command: 'http%3A%2F%2Fstream',
        portalUrl: 'http://portal',
        categoryId: 'cat',
        drmType: 'widevine',
        manifestType: 'hls',
      );

      expect(
        resolver.resolveBookmarkChannel(channelBookmark)!.name,
        'Channel Snapshot',
      );
      expect(
        resolver.resolveBookmarkChannel(channelBookmark)!.command,
        'http://encoded',
      );
      expect(
        resolver.resolveBookmarkChannel(vodBookmark)!.name,
        'VOD Snapshot',
      );
      final legacy = resolver.resolveBookmarkChannel(legacyBookmark)!;
      expect(legacy.command, 'http://stream');
      expect(legacy.drmType, 'widevine');
      expect(legacy.manifestType, 'hls');
    },
  );

  test('resolveSeriesCategoryId_mapsDbIdToApiCategoryForSeriesAccounts', () {
    const account = ResolverAccount(
      accountName: 'resolver-series',
      dbId: 'resolver-series-id',
      action: ResolverAccountAction.series,
      cacheEnabled: true,
    );
    const categories = [
      ResolverCategory(dbId: 'local-row-1', categoryId: 'api-cat'),
    ];

    expect(
      resolver.resolveSeriesCategoryId(
        account,
        'local-row-1',
        categories: categories,
      ),
      'api-cat',
    );
    expect(
      resolver.resolveSeriesCategoryId(
        account,
        'raw-cat',
        categories: categories,
      ),
      'raw-cat',
    );
    const noCache = ResolverAccount(
      accountName: 'resolver-series',
      dbId: 'resolver-series-id',
      action: ResolverAccountAction.series,
      cacheEnabled: false,
    );
    expect(
      resolver.resolveSeriesCategoryId(
        noCache,
        'live:resolver-series-id:api-cat',
        categories: const [],
      ),
      'api-cat',
    );
    const live = ResolverAccount(
      accountName: 'resolver-series',
      dbId: 'resolver-series-id',
      action: ResolverAccountAction.itv,
      cacheEnabled: true,
    );
    expect(
      resolver.resolveSeriesCategoryId(
        live,
        'local-row-1',
        categories: categories,
      ),
      '',
    );
  });

  test('bookmarkSourceCategoryIsIndependentOfItsUserGroup', () {
    const account = ResolverAccount(
      accountName: 'account',
      dbId: 'account',
      action: ResolverAccountAction.series,
      cacheEnabled: true,
    );
    const bookmark = ResolverBookmark(
      accountName: 'account',
      channelId: 'episode',
      channelName: 'Episode',
      command: 'cmd',
      portalUrl: 'portal',
      categoryId: 'user-group',
      categoryJson:
          '{"dbId":"local-series-row","categoryId":"provider-category"}',
    );
    expect(
      resolver.resolveBookmarkSourceCategoryId(account, bookmark),
      'provider-category',
    );

    const withoutUserGroup = ResolverBookmark(
      accountName: 'account',
      channelId: 'episode',
      channelName: 'Episode',
      command: 'cmd',
      portalUrl: 'portal',
      categoryJson:
          '{"dbId":"local-series-row","categoryId":"provider-category"}',
    );
    expect(
      resolver.resolveBookmarkSourceCategoryId(account, withoutUserGroup),
      'provider-category',
    );
  });

  test('bookmarkSourceCategoryUsesProviderIdWhenCachingIsDisabledAndCategoryRowsAreAbsent', () {
    const account = ResolverAccount(
      accountName: 'no-cache-series',
      dbId: 'no-cache-series-id',
      action: ResolverAccountAction.series,
      cacheEnabled: false,
    );
    const bookmark = ResolverBookmark(
      accountName: 'no-cache-series',
      channelId: 'series-1',
      channelName: 'Series One',
      command: 'cmd://series-1',
      portalUrl: 'portal',
      categoryId: 'favorites',
      categoryJson: '{"dbId":"live:no-cache-series-id:provider-category","categoryId":"provider-category"}',
    );

    expect(
      resolver.resolveBookmarkSourceCategoryId(account, bookmark),
      'provider-category',
    );
    expect(
      resolver.resolveSeriesCategoryId(
        account,
        'live:no-cache-series-id:provider-category',
        categories: const [],
      ),
      'provider-category',
    );
  });

  test(
    'bookmarkPlaybackUsesSavedSnapshotsWithoutLoadingCategoriesOrChannels',
    () {
      const account = ResolverAccount(
        accountName: 'bookmark-no-cache',
        dbId: 'bookmark-no-cache-id',
        action: ResolverAccountAction.series,
        cacheEnabled: false,
      );
      const bookmark = ResolverBookmark(
        accountName: 'bookmark-no-cache',
        channelId: 'episode-1',
        channelName: 'Episode One',
        command: 'cmd',
        portalUrl: 'portal',
        categoryId: 'favorites',
        accountAction: ResolverAccountAction.series,
        categoryJson: '{"dbId":"live:bookmark-no-cache-id:provider-series","categoryId":"provider-series"}',
        channelJson: '{"channelId":"episode-1","name":"Episode One","cmd":"http://stream/episode-1.mkv"}',
      );
      const response = ResolverPlayerResponse('http://resolved/episode-1.mkv');
      var categoryReads = 0;
      var channelReads = 0;
      ResolverAccount? playbackAccount;
      ResolverChannel? playbackChannel;
      String? playbackChannelId;
      String? playbackParentId;
      String? playbackCategoryId;
      final dependencies = PlayerResolverDependencies(
        findBookmark: (id) => id == 'bookmark-id' ? bookmark : null,
        findAccounts: () => {'bookmark-no-cache': account},
        loadCategories: () {
          categoryReads++;
          return const [];
        },
        loadChannels: () {
          channelReads++;
          return const [];
        },
        play: (account, channel, channelId, parentId, categoryId) {
          playbackAccount = account;
          playbackChannel = channel;
          playbackChannelId = channelId;
          playbackParentId = parentId;
          playbackCategoryId = categoryId;
          return response;
        },
      );

      final resolved = resolver.resolveBookmarkPlayback(
        bookmarkId: 'bookmark-id',
        mode: 'series',
        seriesParentId: 'show-1',
        dependencies: dependencies,
      );

      expect(playbackAccount!.cacheEnabled, isFalse);
      expect(playbackChannel!.command, 'http://stream/episode-1.mkv');
      expect(playbackChannelId, 'episode-1');
      expect(playbackParentId, 'show-1');
      expect(playbackCategoryId, 'provider-series');
      expect(resolved, same(response));
      expect(categoryReads, 0);
      expect(channelReads, 0);
    },
  );
}
