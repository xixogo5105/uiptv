import 'package:desktop_flutter/backend/m3u_cache_reload_contract.dart';
import 'package:test/test.dart';

void main() {
  group('M3uCacheReloaderPlaylistSwitchTest', () {
    test('reloadCache_replacesOldCategoriesWhenPlaylistGroupingChanges', () {
      const reloader = M3uCacheReloadContract();
      const firstPlaylist = '''
#EXTM3U
#EXTINF:-1 tvg-id="c1" group-title="News",Channel One
http://example.com/one.m3u8
#EXTINF:-1 tvg-id="c2" group-title="Sports",Channel Two
http://example.com/two.m3u8
''';
      const changedPlaylist = '''
#EXTM3U
#EXTINF:-1 tvg-id="l1" group-title="English",Channel One
http://example.com/one.m3u8
#EXTINF:-1 tvg-id="l2" group-title="Spanish",Channel Two
http://example.com/two.m3u8
#EXTINF:-1 tvg-id="l3" group-title="French",Channel Three
http://example.com/three.m3u8
''';

      expect(reloader.reloadPlaylist(firstPlaylist).categoryTitles, containsAll(['News', 'Sports']));
      final changed = reloader.reloadPlaylist(changedPlaylist);
      expect(changed.categoryTitles, containsAll(['English', 'Spanish', 'French']));
      expect(changed.categoryTitles, isNot(contains('News')));
      expect(changed.categoryTitles, isNot(contains('Sports')));
      expect(changed.categoryTitles, {'All', 'English', 'Spanish', 'French'});
    });

    test('reloadCache_streamsReadableLocalPlaylistAndKeepsAllBucketComplete', () {
      const reloader = M3uCacheReloadContract();
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="shared" group-title="News;Sports",Shared Channel
http://example.com/shared.m3u8
#EXTINF:-1 tvg-id="blank",No Group
http://example.com/blank.m3u8
#EXTINF:-1 tvg-id="all-only" group-title="All",All Only
http://example.com/all-only.m3u8
''';
      final result = reloader.reloadPlaylist(playlist);

      expect(result.categoryTitles, {'All', 'News', 'Sports', 'Uncategorized'});
      expect(result.usedMaterializedFallback, isFalse,
          reason: 'A readable local playlist must use the streaming reload path');
      expect(
        result.channelNamesByCategory['All']!.toSet(),
        {'Shared Channel', 'No Group', 'All Only'},
      );
      expect(result.channelNamesByCategory['News'], ['Shared Channel']);
      expect(result.channelNamesByCategory['Sports'], ['Shared Channel']);
      expect(result.channelNamesByCategory['Uncategorized'], ['No Group']);
      expect(result.channelCountForAccount, 6);
    });
  });
}
