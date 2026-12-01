import 'package:desktop_flutter/backend/m3u_cache_category_filter.dart';
import 'package:desktop_flutter/backend/m3u_cache_reload_helpers.dart';
import 'package:test/test.dart';

void main() {
  M3uCacheChannel channel(String id, String name) =>
      (channelId: id, name: name, command: 'http://example.test/$id');

  test('remoteM3uSourceAllowsRawQuerySeparators', () async {
    const playlistUrl =
        'https://playlist.invalid/export.m3u8?countries=aa|bb|cc&kind=live';
    String? openedUrl;
    String? openedMethod;
    Map<String, String>? openedHeaders;
    final entries = <M3uReloadEntry>[];

    await M3uCacheReloadHelpers.forEachM3uEntry(
      playlistUrl: playlistUrl,
      openStream: (url, headers, method) async {
        openedUrl = url;
        openedHeaders = headers;
        openedMethod = method;
        return '#EXTM3U\n#EXTINF:-1 tvg-id="fake-news" group-title="News",Fake News\nhttps://stream.invalid/live/fake-news.m3u8\n';
      },
      parse: (body) {
        expect(body, startsWith('#EXTM3U'));
        return [(title: 'Fake News', groupTitle: 'News')];
      },
      onEntry: entries.add,
    );

    expect(openedUrl, playlistUrl);
    expect(openedHeaders, {'User-Agent': 'UIPTV'});
    expect(openedMethod, 'GET');
    expect(entries, [(title: 'Fake News', groupTitle: 'News')]);
  });

  test('privateM3uHelpersCoverHiddenBucketsAndSourceEligibility', () {
    const hidden = (rowId: 'hidden', title: 'Hidden', categoryId: 'hidden');
    const visible = (rowId: 'visible', title: 'Visible', categoryId: 'visible');
    final hiddenKeys = M3uCacheReloadHelpers.hiddenM3uCategoryKeys(
      [hidden, visible],
      [visible],
    );
    expect(hiddenKeys, {'hidden'});

    final hiddenChannel = channel('shared', 'Hidden');
    final visibleChannel = channel('visible', 'Visible');
    final buckets = <String, List<M3uCacheChannel>>{
      'Hidden': [hiddenChannel],
      'Visible': [hiddenChannel, visibleChannel],
    };
    M3uCacheReloadHelpers.removeHiddenM3uCategoryChannels(
      buckets,
      [hidden, visible],
      [visible],
    );
    expect(buckets, isNot(contains('Hidden')));
    expect(buckets['Visible'], [visibleChannel]);

    M3uCacheReloadHelpers.applyM3uChannelCensoring(null);
    expect(M3uCacheReloadHelpers.totalChannels(null), 0);
    expect(
      () => M3uCacheReloadHelpers.releaseList(List.unmodifiable(['x'])),
      returnsNormally,
    );
    expect(M3uCacheReloadHelpers.categoryTitleKeys(null), isEmpty);

    final channelKeys = <String>{};
    M3uCacheReloadHelpers.collectChannelKeys([
      null,
      hiddenChannel,
    ], channelKeys);
    expect(channelKeys, {'id:shared'});
    final releasable = <String, List<M3uCacheChannel>>{
      'mutable': [hiddenChannel],
      'immutable': List.unmodifiable([visibleChannel]),
    };
    M3uCacheReloadHelpers.releaseChannelMap(releasable);
    expect(releasable, isEmpty);

    expect(
      M3uCacheReloadHelpers.canReadFreshCategoriesFromSource(
        accountType: null,
        playlistPath: null,
      ),
      isFalse,
    );
    expect(
      M3uCacheReloadHelpers.canReadFreshCategoriesFromSource(
        accountType: 'M3U8_URL',
        playlistPath: ' ',
      ),
      isFalse,
    );
    expect(
      M3uCacheReloadHelpers.canReadFreshCategoriesFromSource(
        accountType: 'M3U8_URL',
        playlistPath: 'https://playlist.test/list.m3u8',
      ),
      isTrue,
    );
  });
}
