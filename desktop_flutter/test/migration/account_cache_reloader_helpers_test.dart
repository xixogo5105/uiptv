import 'package:desktop_flutter/backend/account_cache_reloader_helpers_contract.dart';
import 'package:test/test.dart';

void main() {
  group('AbstractAccountCacheReloaderCoverageTest', () {
    test('normalizesAndMergesProviderItemsWithoutLosingCanonicalIds', () {
      const helper = AbstractAccountCacheReloaderContract();
      const first = CacheReloaderCategory(providerId: 'provider-1', title: ' News ', alias: 'news');
      const duplicate = CacheReloaderCategory(providerId: 'provider-2', title: 'news', alias: 'news-duplicate');
      const byId = CacheReloaderCategory(providerId: 'provider-3', title: '', alias: 'by-id');
      const noIdentity = CacheReloaderCategory(providerId: 'provider-4', title: '', alias: '');
      final normalized = helper.normalize([first, duplicate, byId, noIdentity, null]);
      expect(normalized.categories, [first, byId, noIdentity]);
      expect(normalized.canonicalIds['provider-2'], 'provider-1');
      expect(helper.lookupCategory('by-id', normalized.canonicalIds), 'by-id');
      expect(helper.lookupCategory('missing', normalized.canonicalIds), 'missing');
      expect(helper.categoryKey(null), '');

      const byChannelId = CacheReloaderChannel(id: 'ID-1', name: 'One', categoryId: '', command: '');
      const duplicateId = CacheReloaderChannel(id: 'id-1', name: 'Different', categoryId: '', command: '');
      const byName = CacheReloaderChannel(id: '', name: 'Same Name', categoryId: '', command: '');
      const duplicateName = CacheReloaderChannel(id: '', name: ' same name ', categoryId: '', command: '');
      const byCommand = CacheReloaderChannel(id: '', name: '', categoryId: '', command: 'http://stream/one');
      const duplicateCommand = CacheReloaderChannel(id: '', name: '', categoryId: '', command: 'HTTP://STREAM/ONE');
      final merged = helper.mergeChannels([byChannelId, duplicateId, byName, duplicateName, byCommand, duplicateCommand, null]);
      expect(merged.channels, hasLength(3));
      expect(merged.channels[0].id, 'ID-1');
      expect(merged.channels[1].name, 'Same Name');
      expect(merged.channels[2].command, 'http://stream/one');
      expect(helper.categoryIds([first, byId]), {'provider-1', 'provider-3'});
    });

    test('retainsOnlyVisibleCategoryChannelsAndCountsCensoring', () {
      const helper = AbstractAccountCacheReloaderContract();
      const visible = CacheReloaderChannel(id: 'visible', name: 'Visible', categoryId: 'v', command: '');
      const hidden = CacheReloaderChannel(id: 'hidden', name: 'Hidden', categoryId: 'h', command: '');
      const unknown = CacheReloaderChannel(id: 'unknown', name: 'Unknown', categoryId: '', command: '');
      expect(helper.retainVisibleChannels([visible, hidden, unknown], {'v', 'h'}, {'v'}), [visible, unknown]);
      expect(helper.uniqueChannelCount({
        'one': [visible, const CacheReloaderChannel(id: 'visible', name: 'Visible', categoryId: 'v', command: '')],
        'two': [hidden, null],
      }), 2);
      expect(helper.uniqueChannelCount(null), 0);
      expect(helper.censoredItemCount(4, 2, true), 2);
      expect(helper.censoredItemCount(4, 2, false), 0);
      expect(helper.wasEverythingRemovedByCensoring(2, 0, true), isTrue);
      expect(helper.wasEverythingRemovedByCensoring(0, 0, true), isFalse);
      expect(helper.wasEverythingRemovedByCensoring(2, 0, false), isFalse);
    });

    test('buildsProviderParametersAndParsesLocalM3uCategories', () {
      const helper = AbstractAccountCacheReloaderContract();
      expect(helper.categoryParameters('itv')['action'], 'get_genres');
      expect(helper.categoryParameters('vod')['action'], 'get_categories');
      expect(helper.allChannelParameters(4, 50)['p'], '4');
      expect(helper.allChannelParameters(4, 50)['per_page'], '50');
      expect(helper.allChannelParameters(null, null), isNot(contains('p')));
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="news-id" group-title="News;Sports",News One
https://stream.test/news
#EXTINF:-1 group-title="",No Group
https://stream.test/no-group
''';
      final result = helper.parseLocalM3u(playlist);
      expect(result.categories, contains('News'));
      expect(result.entries, hasLength(3));
      expect(result.channelsByCategory['News'], hasLength(1));
      expect(result.channelsByCategory['Uncategorized'], hasLength(1));
      expect(result.channelsByCategory['All'], hasLength(2));
      final convertedNoId = helper.convertPlaylistEntry(const CacheReloaderPlaylistEntry(
        id: '', groupTitle: 'News', name: 'No id', command: 'https://stream.test/no-id',
      ));
      expect(convertedNoId.id, isNotEmpty);
      expect(convertedNoId.name, 'No id');
      final convertedMetadata = helper.convertPlaylistEntry(const CacheReloaderPlaylistEntry(
        id: 'guide-id', groupTitle: 'News', name: 'Metadata',
        command: 'https://stream.test/metadata',
        metadata: {
          'tvg-chno': '12', 'tvg-shift': '1.5',
          'extvlcopt': {'http-user-agent': 'Playlist Agent', 'http-referrer': 'https://example.test'},
          'http-user-agent': 'Custom Agent', 'custom': {'unknown': ['keep', 42]},
        },
      ));
      expect(convertedMetadata.number, '12');
      expect(convertedMetadata.metadata['tvg-shift'], '1.5');
      expect(convertedMetadata.metadata['extvlcopt'], {
        'http-user-agent': 'Playlist Agent', 'http-referrer': 'https://example.test',
      });
      expect(convertedMetadata.metadata['http-user-agent'], 'Custom Agent');
      expect(convertedMetadata.metadata['custom'], {'unknown': ['keep', 42]});
    });

    test('filteringFlagsRespectPauseStateAndParentalLock', () {
      const helper = AbstractAccountCacheReloaderContract();
      expect(helper.categoryCensoring(parentalLock: null, paused: false), isTrue);
      expect(helper.categoryCensoring(parentalLock: true, paused: false), isTrue);
      expect(helper.categoryCensoring(parentalLock: false, paused: false), isFalse);
      expect(helper.channelCensoring(parentalLock: null, paused: false), isTrue);
      expect(helper.channelCensoring(parentalLock: true, paused: false), isTrue);
      expect(helper.channelCensoring(parentalLock: false, paused: false), isFalse);
    });
  });
}
