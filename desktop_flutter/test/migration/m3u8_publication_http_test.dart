import 'dart:io';

import 'package:desktop_flutter/backend/m3u8_publication_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpM3u8ServersTest', () {
    test('iptvM3u8Server_returnsM3u8ForM3u8PathAndM3uPath', () async {
      final directory = await Directory.systemTemp.createTemp('m3u8-http-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/local.m3u8');
      await file.writeAsString(
        '#EXTM3U\n#EXTINF:-1,Local Channel\nhttp://local/stream.ts\n',
      );
      final handler = IptvM3u8PublicationHandler(
        getPublishedPlaylist: (_) => file.readAsStringSync(),
      );

      final m3u8 = handler.handle(requestPath: '/iptv.m3u8');
      expect(m3u8.statusCode, 200);
      expect(m3u8.contentType, 'vnd.apple.mpegurl');
      expect(m3u8.body, contains('#EXTM3U'));
      expect(m3u8.body, contains('Local Channel'));

      final m3u = handler.handle(requestPath: '/iptv.m3u');
      expect(m3u.statusCode, 200);
      expect(m3u.body, contains('#EXTM3U'));
    });

    test('iptvM3u8Server_usesRequestHostForEmbeddedBookmarkEntries', () {
      const bookmarkId = 'bookmark-db-id';
      String? receivedHost;
      final handler = IptvM3u8PublicationHandler(
        getPublishedPlaylist: (host) {
          receivedHost = host;
          return '#EXTM3U\nhttp://$host/bookmarkEntry.ts?bookmarkId=$bookmarkId\n';
        },
      );

      final response = handler.handle(
        requestPath: '/iptv.m3u8',
        requestHost: '192.168.0.210:8080',
      );

      expect(response.statusCode, 200);
      expect(receivedHost, '192.168.0.210:8080');
      expect(
        response.body,
        contains(
          'http://192.168.0.210:8080/bookmarkEntry.ts?bookmarkId=$bookmarkId',
        ),
      );
      expect(
        response.body,
        isNot(
          contains(
            'http://127.0.0.1:8080/bookmarkEntry.ts?bookmarkId=$bookmarkId',
          ),
        ),
      );
    });

    test('m3u8BookmarkEntry_whenBookmarkIdMissing_doesNothing', () {
      final handler = _entryHandler(findBookmark: (_) => null);

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/m3u8BookmarkEntry?x=1',
      );

      expect(response.statusCode, 404);
      expect(response.body, isEmpty);
    });

    test('m3u8BookmarkEntry_whenBookmarkNotFound_doesNothing', () {
      String? receivedId;
      final handler = _entryHandler(
        findBookmark: (id) {
          receivedId = id;
          return null;
        },
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/m3u8BookmarkEntry?bookmarkId=404',
      );

      expect(receivedId, '404');
      expect(response.statusCode, 404);
      expect(response.body, isEmpty);
    });

    test('m3u8BookmarkEntry_coversSeriesChannelVodAndFallbackBranches', () {
      final bookmarks = {
        'series': _bookmark(
          id: 'series',
          name: 'Series Episode',
          seriesJson: '{"id":"ep-7","title":"Episode 7","cmd":"ffmpeg http://series/7.ts","info":{"movie_image":"http://img/7.png"}}',
        ),
        'channel': _bookmark(
          id: 'channel',
          name: 'Channel Two',
          channelJson: '{"channelId":"json-2","name":"Json Name","cmd":"ffmpeg http://channel/2.ts"}',
        ),
        'vod': _bookmark(
          id: 'vod',
          name: 'Channel Three',
          vodJson: '{"channelId":"vod-3","name":"Vod Name","cmd":"ffmpeg http://vod/3.ts"}',
        ),
        'legacy': _bookmark(
          id: 'legacy',
          name: 'Legacy',
          storedCommand: 'ffmpeg%20http%3A%2F%2Flegacy%2F4.ts',
        ),
      };
      final handler = _entryHandler(findBookmark: (id) => bookmarks[id]);

      for (final idAndUrl in const [
        ('series', 'http://series/7.ts'),
        ('channel', 'http://channel/2.ts'),
        ('vod', 'http://vod/3.ts'),
        ('legacy', 'http://legacy/4.ts'),
      ]) {
        final response = handler.handle(
          method: 'GET',
          requestTarget: '/m3u8BookmarkEntry?bookmarkId=${idAndUrl.$1}',
        );
        _expectRedirect(response, idAndUrl.$2);
      }
      expect(
        bookmarks['legacy']!.storedCommand,
        'ffmpeg%20http%3A%2F%2Flegacy%2F4.ts',
      );
    });

    test('m3u8BookmarkEntry_resolvesMasterPlaylistWhenFeatureEnabled', () {
      final requested = <String>[];
      final handler = _entryHandler(
        findBookmark: (_) => _bookmark(
          id: 'master-enabled',
          name: 'Channel One',
          storedCommand: 'ffmpeg%20http%3A%2F%2Forigin%2Fmaster.m3u8',
        ),
        globalResolutionEnabled: (_) => true,
        resolveMasterPlaylist: (url) {
          requested.add(url);
          return 'http://origin/variant.m3u8';
        },
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/m3u8BookmarkEntry?bookmarkId=master-enabled',
      );

      _expectRedirect(response, 'http://origin/variant.m3u8');
      expect(requested, ['http://origin/master.m3u8']);
    });

    test('m3u8BookmarkEntry_keepsOriginalUrlWhenFeatureDisabled', () {
      var resolveCalls = 0;
      final handler = _entryHandler(
        findBookmark: (_) => _bookmark(
          id: 'master-disabled',
          name: 'Channel One',
          storedCommand: 'ffmpeg%20http%3A%2F%2Forigin%2Fmaster.m3u8',
        ),
        globalResolutionEnabled: (_) => false,
        resolveMasterPlaylist: (_) {
          resolveCalls++;
          return 'http://origin/variant.m3u8';
        },
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/m3u8BookmarkEntry?bookmarkId=master-disabled',
      );

      _expectRedirect(response, 'http://origin/master.m3u8');
      expect(resolveCalls, 0);
    });

    test(
      'm3u8BookmarkEntry_resolvesMasterPlaylistWhenAccountOverrideEnabled',
      () {
        final requested = <String>[];
        final handler = _entryHandler(
          findBookmark: (_) => _bookmark(
            id: 'account-override',
            name: 'Channel One',
            storedCommand: 'ffmpeg%20http%3A%2F%2Forigin%2Fmaster.m3u8',
            resolveAccountOverride: true,
          ),
          globalResolutionEnabled: (_) => false,
          resolveMasterPlaylist: (url) {
            requested.add(url);
            return 'http://origin/variant.m3u8';
          },
        );

        final response = handler.handle(
          method: 'GET',
          requestTarget: '/m3u8BookmarkEntry?bookmarkId=account-override',
        );

        _expectRedirect(response, 'http://origin/variant.m3u8');
        expect(requested, ['http://origin/master.m3u8']);
      },
    );

    test('m3u8BookmarkEntry_setsPublishedEntryWebActivityDescription', () {
      final handler = _entryHandler(
        findBookmark: (_) => _bookmark(
          id: 'published',
          name: 'Episode One',
          accountName: 'published-account',
          categoryTitle: 'Drama',
          storedCommand: 'ffmpeg%20http%3A%2F%2Forigin%2Fepisode-one.ts',
        ),
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/bookmarkEntry.ts?bookmarkId=published',
      );

      expect(response.statusCode, 307);
      expect(
        response.activityDescription,
        contains('Played published M3U entry "Episode One"'),
      );
      expect(response.activityDescription, contains('published-account'));
      expect(response.activityDescription, contains('Drama'));
    });

    test('bingeWatchPlaylistServer_returnsDynamicPlaylist', () {
      final handler = BingeWatchPlaylistHttpHandler(
        renderPlaylist: (token) =>
            '#EXTM3U\nhttp://localhost/bingwatch?token=$token&episodeId=ep-21\n'
            'http://localhost/bingwatch?token=$token&episodeId=ep-22\n',
        listItems: (_) => const [
          (episodeName: 'Episode 1', season: '2', episodeNumber: '1'),
          (episodeName: 'Episode 2', season: '2', episodeNumber: '2'),
        ],
      );

      final response = handler.handle('/bingewatch.m3u8?token=token-1');

      expect(response.statusCode, 200);
      expect(response.body, contains('/bingwatch?token='));
      expect(response.body, contains('episodeId=ep-21'));
      expect(
        response.activityDescription,
        contains('Downloaded a binge-watch playlist starting with "Episode 1"'),
      );
      expect(response.activityDescription, contains('2 episodes'));
    });

    test('bingeWatchEntryServer_redirectsToFreshPlayerUrl', () {
      final handler = BingeWatchEpisodeHttpHandler(
        resolveEpisode: (token, episodeId) {
          expect(token, 'token-1');
          expect(episodeId, 'ep-22');
          return (
            url: 'http://stream.example/ep-22.m3u8',
            episodeName: 'Episode 2',
            season: '2',
            episodeNumber: '2',
          );
        },
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/bingwatch?token=token-1&episodeId=ep-22',
      );

      expect(response.statusCode, 307);
      expect(response.location, 'http://stream.example/ep-22.m3u8');
      expect(
        response.activityDescription,
        contains('Played binge-watch episode "Episode 2"'),
      );
      expect(response.activityDescription, contains('Season 2, Episode 2'));
    });
  });
}

PublishedM3u8BookmarkEntryHandler _entryHandler({
  required PublishedM3u8Bookmark? Function(String databaseId) findBookmark,
  bool Function(PublishedM3u8Bookmark bookmark)? globalResolutionEnabled,
  String? Function(String playlistUrl)? resolveMasterPlaylist,
}) => PublishedM3u8BookmarkEntryHandler(
  findBookmark: findBookmark,
  globalResolutionEnabled: globalResolutionEnabled ?? (_) => false,
  resolveMasterPlaylist: resolveMasterPlaylist ?? (url) => url,
);

PublishedM3u8Bookmark _bookmark({
  required String id,
  required String name,
  String accountName = 'bookmark-account',
  String categoryTitle = 'Sports',
  String storedCommand = 'ffmpeg%20http%3A%2F%2Foriginal%2Fstream.ts',
  String? seriesJson,
  String? channelJson,
  String? vodJson,
  bool resolveAccountOverride = false,
}) => PublishedM3u8Bookmark(
  databaseId: id,
  accountId: accountName,
  accountName: accountName,
  categoryTitle: categoryTitle,
  channelName: name,
  storedCommand: storedCommand,
  seriesJson: seriesJson,
  channelJson: channelJson,
  vodJson: vodJson,
  resolveAccountOverride: resolveAccountOverride,
);

void _expectRedirect(PublishedM3u8BookmarkEntryResponse response, String url) {
  expect(response.statusCode, 307);
  expect(response.location, url);
  expect(response.body, isEmpty);
}
