import 'package:desktop_flutter/backend/provider_identity_contract.dart';
import 'package:test/test.dart';

void main() {
  group('ProviderIdentityContractTest', () {
    final account = ProviderIdentityAccount(
      dbId: 'account-db',
      type: 'XTREME_API',
    );
    final category = ProviderIdentityCategory(
      dbId: 'category-db',
      providerId: 'portal-category-900',
      accountDbId: account.dbId,
    );
    final channel = ProviderIdentityChannel(
      dbId: 'channel-db',
      providerId: 'provider-channel-77',
      categoryDbId: category.dbId,
      accountDbId: account.dbId,
      name: 'Provider Channel',
    );

    ProviderIdentityContract contract({
      ProviderIdentityFindAccount? findAccount,
      ProviderIdentityFindCategory? findCategory,
      ProviderIdentityLoadChannels? loadChannels,
      ProviderIdentityFindChannel? findChannel,
      ProviderIdentityPlayer? play,
    }) => ProviderIdentityContract(
      findAccount: findAccount ?? (_) => account,
      findCategory: findCategory ?? (_, _, _) => category,
      loadChannels: loadChannels ?? (_, _, _) => [channel],
      findChannel: findChannel ?? (_, _, _) => channel,
      play: play ?? (_, _, _, _, _) => 'http://resolved/live',
    );

    test('listChannelsTranslatesUiCategoryDbIdToProviderCategoryIdBeforeLoadingChannels', () {
      String? loadedProviderCategory;
      String? localLookupCategory;
      final service = contract(
        findCategory: (resolvedAccount, mode, categoryDbId) {
          expect(resolvedAccount, same(account));
          expect(mode, ProviderCatalogMode.series);
          expect(categoryDbId, 'category-db');
          return category;
        },
        loadChannels: (resolvedAccount, providerCategoryId, localDbId) {
          expect(resolvedAccount, same(account));
          loadedProviderCategory = providerCategoryId;
          localLookupCategory = localDbId;
          return [channel];
        },
      );

      final result = service.listChannels(
        accountDbId: 'account-db',
        mode: ProviderCatalogMode.series,
        categoryDbId: 'category-db',
      );

      expect(result.map((item) => item.providerId), ['provider-channel-77']);
      expect(loadedProviderCategory, 'portal-category-900');
      expect(loadedProviderCategory, isNot('category-db'));
      expect(localLookupCategory, 'category-db');
    });

    test('stalkerWebChannelsUseProviderCategoryIdInServerRequestParams', () {
      Map<String, String>? sentParameters;
      final service = contract(
        findAccount: (accountDbId) {
          expect(accountDbId, 'account-db');
          return ProviderIdentityAccount(
            dbId: accountDbId,
            type: 'STALKER_PORTAL',
          );
        },
        findCategory: (_, mode, categoryDbId) {
          expect(mode, ProviderCatalogMode.vod);
          expect(categoryDbId, 'category-db');
          return category;
        },
      );

      final result = service.listStalkerWebChannels(
        accountDbId: 'account-db',
        mode: ProviderCatalogMode.vod,
        categoryDbId: 'category-db',
        fetch: (resolvedAccount, parameters) {
          expect(resolvedAccount.type, 'STALKER_PORTAL');
          sentParameters = parameters;
          return [channel];
        },
      );

      expect(result, isNotEmpty);
      expect(sentParameters?['genre'], 'portal-category-900');
      expect(sentParameters?['genre'], isNot('category-db'));
    });

    test('directLivePlaybackUsesChannelDbIdForLocalLookupButProviderChannelIdForPlayback', () {
      String? channelLookupId;
      ProviderIdentityChannel? playedChannel;
      final service = contract(
        findCategory: (_, mode, categoryDbId) {
          expect(mode, ProviderCatalogMode.live);
          expect(categoryDbId, 'category-db');
          return category;
        },
        findChannel: (resolvedAccount, categoryDbId, localChannelDbId) {
          expect(resolvedAccount, same(account));
          expect(categoryDbId, 'category-db');
          channelLookupId = localChannelDbId;
          return channel;
        },
        play:
            (
              resolvedAccount,
              resolvedChannel,
              episodeId,
              seriesId,
              categoryId,
            ) {
              expect(resolvedAccount, same(account));
              playedChannel = resolvedChannel;
              expect(episodeId, '');
              expect(seriesId, '');
              expect(categoryId, '');
              return 'http://resolved/live';
            },
      );

      final result = service.resolveDirectPlayback(
        accountDbId: 'account-db',
        categoryDbId: 'category-db',
        channelDbId: 'channel-db',
        action: 'itv',
      );

      expect(result, 'http://resolved/live');
      expect(channelLookupId, 'channel-db');
      expect(playedChannel?.dbId, 'channel-db');
      expect(playedChannel?.providerId, 'provider-channel-77');
    });

    test(
      'directLivePlaybackResolvesAllCategoryRowsWithinTheSelectedAccount',
      () {
        var accountScopedLookup = false;
        var playCalls = 0;
        final service = contract(
          findCategory: (_, _, categoryDbId) {
            expect(categoryDbId, 'all');
            return null;
          },
          findChannel: (resolvedAccount, categoryDbId, localChannelDbId) {
            accountScopedLookup =
                resolvedAccount.dbId == 'account-db' &&
                categoryDbId == 'all' &&
                localChannelDbId == 'channel-db';
            return channel;
          },
          play: (_, resolvedChannel, _, _, _) {
            playCalls++;
            expect(resolvedChannel.providerId, 'provider-channel-77');
            return 'http://resolved/live';
          },
        );

        service.resolveDirectPlayback(
          accountDbId: 'account-db',
          categoryDbId: 'all',
          channelDbId: 'channel-db',
          action: 'itv',
        );

        expect(accountScopedLookup, isTrue);
        expect(playCalls, 1);
      },
    );

    test('directSeriesPlaybackPassesProviderCategoryIdToPlayerService', () {
      ProviderIdentityChannel? playedChannel;
      String? playedEpisodeId;
      String? playedSeriesId;
      String? playedProviderCategoryId;
      final service = contract(
        findCategory: (_, mode, categoryDbId) {
          expect(mode, ProviderCatalogMode.series);
          expect(categoryDbId, 'category-db');
          return category;
        },
        findChannel: (_, _, episodeDbId) {
          expect(episodeDbId, 'episode-db');
          return ProviderIdentityChannel(
            dbId: episodeDbId,
            providerId: 'provider-episode-44',
            categoryDbId: 'category-db',
            accountDbId: 'account-db',
            name: 'Episode 44',
          );
        },
        play: (_, resolvedChannel, episodeId, seriesId, providerCategoryId) {
          playedChannel = resolvedChannel;
          playedEpisodeId = episodeId;
          playedSeriesId = seriesId;
          playedProviderCategoryId = providerCategoryId;
          return 'http://resolved/series';
        },
      );

      service.resolveDirectPlayback(
        accountDbId: 'account-db',
        categoryDbId: 'category-db',
        channelDbId: 'episode-db',
        action: 'series',
        episodeId: 'provider-episode-44',
        seriesId: 'provider-series-55',
      );

      expect(playedChannel?.providerId, 'provider-episode-44');
      expect(playedEpisodeId, 'provider-episode-44');
      expect(playedSeriesId, 'provider-series-55');
      expect(playedProviderCategoryId, 'portal-category-900');
    });
  });
}
