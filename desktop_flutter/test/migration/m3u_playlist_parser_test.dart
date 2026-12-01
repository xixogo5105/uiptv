import 'dart:io';

import 'package:desktop_flutter/backend/m3u_playlist_parser.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const parser = M3uPlaylistParser();

  Future<File> playlistFile(String content) async {
    final directory = await Directory.systemTemp.createTemp('uiptv-playlist-');
    addTearDown(() => directory.delete(recursive: true));
    return File.fromUri(directory.uri.resolve('fixture.m3u'))
        .writeAsString(content);
  }

  Future<List<M3uPlaylistEntry>> parseContent(String content) async {
    final file = await playlistFile(content);
    return parser.parseChannels(file.path);
  }

  Set<String> groups(Iterable<M3uPlaylistEntry> entries) =>
      entries.map((entry) => entry.groupTitle).toSet();

  const remoteSource = 'https://playlist.test/live.m3u';

  MockClient playlistClient(String body, {int statusCode = 200}) {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url, Uri.parse(remoteSource));
      expect(request.headers[HttpHeaders.userAgentHeader], 'UIPTV');
      return http.Response(body, statusCode);
    });
    addTearDown(client.close);
    return client;
  }

  group('resolvesChannelUrlVariants', () {
    for (final (name, content, title, url) in [
      (
        'parses standard entry',
        '''
#EXTM3U
#EXTINF:-1 tvg-id="a" group-title="G",Alpha
https://example.com/live/alpha.m3u8
''',
        'Alpha',
        'https://example.com/live/alpha.m3u8',
      ),
      (
        'skips separator and uses following valid url',
        '''
#EXTM3U
#EXTINF:-1 group-title="Sports",WWE Network
🔹🔹🔹 [LINE] 🔹🔹🔹
https://example.com/wwe/master.m3u8
''',
        'WWE Network',
        'https://example.com/wwe/master.m3u8',
      ),
      (
        'skips header text and uses following valid url',
        '''
#EXTM3U
#EXTINF:-1 group-title="X",Anwar TV2 (720p)
Astro Go:
https://example.com/anwar/stream.m3u8
''',
        'Anwar TV2 (720p)',
        'https://example.com/anwar/stream.m3u8',
      ),
    ]) {
      test(name, () async {
        final entries = await parseContent(content);
        expect(entries, hasLength(1));
        expect(entries.single.title, title);
        expect(entries.single.sourceUrl, url);
      });
    }
  });

  test('normalizesEscapedUrlForms', () async {
    final entries = await parseContent(r'''
#EXTM3U
#EXTINF:-1 group-title="Radio",SYOK Classic Rock
https:\u002F\u002Fradio.test\u002Fapi\u002Flivestream-redirect\u002FMYXFMAAC_48.aac
''');
    expect(entries, hasLength(1));
    expect(
      entries.single.sourceUrl,
      'https://radio.test/api/livestream-redirect/MYXFMAAC_48.aac',
    );
  });

  test('parsesKodiPipeSeparatedHttpHeadersFromStreamUrls', () async {
    final entries = await parseContent('''
#EXTM3U
#EXTINF:-1 tvg-id="headers",Headers
https://example.test/live.m3u8|user-agent=Kodi%20Agent&referer=https://guide.example/
''');
    final entry = entries.first;
    final options = entry.metadata?['extvlcopt'] as Map?;
    final urlHeaders = entry.metadata?['urlHeaders'] as Map?;
    expect(entry.sourceUrl, 'https://example.test/live.m3u8');
    expect(options?['http-user-agent'], 'Kodi%20Agent');
    expect(options?['http-referrer'], 'https://guide.example/');
    expect(urlHeaders?['referer'], 'https://guide.example/');
  });

  test('mapsComClearKeyAlphaAndParsesClearKeys', () async {
    const id = '0123456789abcdef0123456789abcdef';
    const key = 'fedcba9876543210fedcba9876543210';
    final entries = await parseContent('''
#EXTM3U
#EXTINF:-1 group-title="Sports",NFL
#KODIPROP:inputstream.adaptive.license_type=com.clearkey.alpha
#KODIPROP:inputstream.adaptive.license_key=$id:$key
https://stream.test/master.mpd
''');
    expect(entries, hasLength(1));
    expect(entries.single.drmType, 'org.w3.clearkey');
    expect(entries.single.clearKeys, isNotNull);
    expect(entries.single.clearKeys?[id], key);
  });

  test('doesNotCreateEntryWhenNoValidUrlExists', () async {
    final entries = await parseContent('''
#EXTM3U
#EXTINF:-1 group-title="Sports",Broken Channel
-----
Section Header
🔹🔹🔹
#EXTINF:-1 group-title="Sports",Next Channel
https://example.com/next.m3u8
''');
    expect(entries, hasLength(1));
    expect(entries.single.title, 'Next Channel');
  });

  test('splitsSemicolonSeparatedGroupTitlesForChannelEntries', () async {
    final entries = await parseContent('''
#EXTM3U
#EXTINF:-1 tvg-id="shared" group-title="News; Sports ;News",Shared Channel
https://example.com/shared.m3u8
''');
    expect(entries, hasLength(2));
    expect(groups(entries), {'News', 'Sports'});
    expect(entries.map((entry) => entry.title), everyElement('Shared Channel'));
  });

  test('splitsSemicolonSeparatedGroupTitlesForCategories', () async {
    final file = await playlistFile('''
#EXTM3U
#EXTINF:-1 tvg-id="shared" group-title="News;Sports",Shared Channel
https://example.com/shared.m3u8
''');
    expect(
      groups(await parser.parseCategories(file.path)),
      containsAll(['News', 'Sports']),
    );
  });

  test(
    'retainsKodiPlaylistAttributesAndDirectivesAndUsesExtgrpForCategories',
    () async {
      final entries = await parseContent('''
#EXTM3U
#EXTINF:-1 tvg-id="guide.news" tvg-name="News HD" tvg-logo="https://example.test/logo.png" tvg-chno="101" tvg-shift="+1" radio="false" catchup="default" catchup-days="7",News
#EXTGRP:Documentary; Factual
#EXTVLCOPT:http-user-agent=Kodi test agent
#EXTVLCOPT:http-referrer=https://example.test/
#WEBPROP:inputstream.adaptive.manifest_type=hls
#EXT-X-PLAYLIST-TYPE:VOD
https://example.test/news.m3u8
#EXTINF:-1 tvg-id="guide.news2",News Two
https://example.test/news-2.m3u8
#EXTINF:-1 group-title="Sports",Sports
https://example.test/sports.m3u8
#EXTINF:-1,Uncategorized
https://example.test/uncategorized.m3u8
''');
      expect(entries, hasLength(6));
      expect(groups(entries), {
        'Documentary',
        'Factual',
        'Sports',
        'Uncategorized',
      });
      final news = entries.firstWhere((entry) => entry.title == 'News');
      expect(
        groups(
          entries.where(
            (entry) => entry.title == 'News' || entry.title == 'News Two',
          ),
        ),
        {'Documentary', 'Factual'},
      );
      final options = news.metadata?['extvlcopt'] as Map?;
      final properties = news.metadata?['webprop'] as Map?;
      expect(news.id, 'guide.news');
      expect(news.metadata?['tvg-chno'], '101');
      expect(news.metadata?['tvg-name'], 'News HD');
      expect(news.metadata?['catchup'], 'default');
      expect(options?['http-user-agent'], 'Kodi test agent');
      expect(options?['http-referrer'], 'https://example.test/');
      expect(properties?['inputstream.adaptive.manifest_type'], 'hls');
      expect(news.metadata?['playlistType'], 'VOD');

      final file = await playlistFile('''
#EXTM3U
#EXTINF:-1,News
#EXTGRP:Documentary;Factual
https://example.test/news.m3u8
''');
      expect(
        groups(await parser.parseCategories(file.path)),
        containsAll(['Documentary', 'Factual']),
      );
    },
  );

  test('parsesUrlSourcesForHttpAndFileProtocols', () async {
    final transport = playlistClient('''
#EXTM3U
#EXTINF:-1 tvg-id="http-id" tvg-logo="https://img/logo.png" group-title="Remote",Remote Channel
https://stream.test/remote.m3u8
''');
    final remoteChannels = await parser.parseChannels(
      remoteSource,
      client: transport,
    );
    final remoteCategories = await parser.parseCategories(
      remoteSource,
      client: transport,
    );
    expect(remoteChannels, hasLength(1));
    expect(remoteChannels.single.id, 'http-id');
    expect(remoteChannels.single.logo, 'https://img/logo.png');
    expect(groups(remoteCategories), contains('Remote'));

    final file = await playlistFile('''
#EXTM3U
#EXTINF:-1 group-title="File",File Channel
./relative.m3u8
''');
    final localChannels = await parser.parseChannels(file.uri.toString());
    final localCategories = await parser.parseCategories(file.uri.toString());
    expect(localChannels.first.sourceUrl, './relative.m3u8');
    expect(groups(localCategories), contains('File'));
  });

  test('rejectsHttpErrorInsteadOfTreatingErrorPageAsEmptyPlaylist', () async {
    final transport = playlistClient('<html>blocked</html>', statusCode: 403);
    await expectLater(
      parser.parseChannels(remoteSource, client: transport),
      throwsA(
        isA<IOException>().having(
          (error) => error.toString(),
          'message',
          contains('HTTP 403'),
        ),
      ),
    );
  });

  test('streamingChannelParsersMatchCollectingParsers', () async {
    final file = await playlistFile('''
#EXTM3U
#EXTINF:-1 tvg-id="shared" tvg-logo="https://img/shared.png" group-title="News;Sports",Shared Channel
https://stream.test/shared.m3u8
#EXTINF:-1 tvg-id="drm" group-title="Movies",DRM Channel
#KODIPROP:inputstream.adaptive.license_type=clearkey
#KODIPROP:inputstream.adaptive.license_key=abc:def
https://stream.test/drm.mpd
#EXTINF:-1,No Group
relative.ts
''');
    List<Object?> signature(M3uPlaylistEntry entry) => [
      entry.id,
      entry.groupTitle,
      entry.title,
      entry.sourceUrl,
      entry.logo,
      entry.drmType,
      entry.drmLicenseUrl,
      entry.clearKeys,
      entry.inputStreamAddon,
      entry.manifestType,
    ];

    final collected = await parser.parseChannels(file.path);
    final streamedFromPath = await parser.streamChannels(file.path).toList();
    final streamedFromUri = await parser
        .streamChannels(file.uri.toString())
        .toList();
    expect(collected, hasLength(4));
    expect(streamedFromPath.map(signature), collected.map(signature));
    expect(streamedFromUri.map(signature), collected.map(signature));
  });

  test('streamChannelsYieldsBeforeReadingTheWholeFile', () async {
    final directory = await Directory.systemTemp.createTemp(
      'uiptv-m3u-stream-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('large.m3u'));
    final output = await file.open(mode: FileMode.write);
    await output.writeString(
      '#EXTM3U\n#EXTINF:-1 group-title="News",First channel\n'
      'http://stream.test/first.ts\n',
    );
    final filler = List<int>.filled(8192, 0x20);
    for (var index = 0; index < 1024; index++) {
      await output.writeFrom(filler);
      await output.writeByte(0x0a);
    }
    await output.writeByte(0xff);
    await output.close();

    final first = await parser.streamChannels(file.path).first;

    expect(first.title, 'First channel');
  });

  test('wrapsIoFailuresForInvalidPathsAndUrls', () async {
    final file = await playlistFile('#EXTM3U');
    final missing = file.parent.uri.resolve('missing.m3u');
    for (final source in [missing.toFilePath(), missing.toString()]) {
      await expectLater(
        parser.parseChannels(source),
        throwsA(isA<IOException>()),
      );
      await expectLater(
        parser.parseCategories(source),
        throwsA(isA<IOException>()),
      );
    }
  });

  test('categoryParsingAddsUncategorizedAndSkipsInvalidGroups', () async {
    final file = await playlistFile('''
#EXTM3U
#EXTINF:-1 tvg-id="blank"
no-group.mp4
#EXTINF:-1 tvg-id="all" group-title="All",All
all.mp4
#EXTINF:-1 tvg-id="explicit" group-title="Uncategorized",Explicit
explicit.mp4
''');
    final categories = await parser.parseCategories(file.path);
    expect(groups(categories), containsAll(['All', 'Uncategorized']));
    expect(
      categories.any((entry) => entry.id == 'All' && entry.title == 'All'),
      isFalse,
    );
  });

  test('categoryParsingAddsUncategorizedWhenOnlyBlankGroupsExist', () async {
    final file = await playlistFile('''
#EXTM3U
#EXTINF:-1 tvg-id="blank"
no-group.mp4
''');
    expect(
      groups(await parser.parseCategories(file.path)),
      contains('Uncategorized'),
    );
  });

  test('coversDrmMetadataAndUrlHeuristics', () async {
    final entries = await parseContent(r'''
#EXTM3U
#EXTINF:-1 group-title="",No Group
movie.mp4?token=1
#EXTINF:-1 tvg-id="all" group-title="All",All Category Is Skipped
/absolute/path/channel.ts
#EXTINF:-1 group-title="Dash",Widevine Dash
#EXT-X-KEY:METHOD=SAMPLE-AES,URI="https://license.test/wv",KEYFORMAT="com.widevine.alpha"
#KODIPROP:inputstreamaddon=inputstream.adaptive
#KODIPROP:inputstream.adaptive.manifest_type=mpd
#KODIPROP:inputstream.adaptive.license_key=https://license.test/k
stream.mpd
#EXTINF:-1 group-title="Clear",Clear Key Json
#KODIPROP:inputstream.adaptive.license_type=clearkey
#KODIPROP:inputstream.adaptive.license_key={"kid":"key"}
C:\\media\\local.ts
#EXTINF:-1 group-title="Clear",Malformed Clear Key Falls Back
#KODIPROP:inputstream.adaptive.license_type=org.w3.clearkey
#KODIPROP:inputstream.adaptive.license_key={bad}
../up/stream.aac
#EXTINF:-1 group-title="Widevine",Widevine License Type
#KODIPROP:inputstream.adaptive.license_type=com.widevine.alpha
#KODIPROP:inputstream.adaptive.license_key=https://license.test/widevine
folder/stream.m3u8
#EXTINF:-1 group-title="Unknown",Unknown License Type
#KODIPROP:inputstream.adaptive.license_type=unknown
#KODIPROP:inputstream.adaptive.license_key=https://license.test/unknown
../up/stream.aac
''');
    expect(entries, hasLength(7));
    expect(entries[0].groupTitle, 'Uncategorized');
    expect(entries[0].sourceUrl, 'movie.mp4?token=1');
    expect(entries[1].sourceUrl, '/absolute/path/channel.ts');
    expect(entries[2].drmType, 'com.widevine.alpha');
    expect(entries[2].drmLicenseUrl, 'https://license.test/k');
    expect(entries[2].inputStreamAddon, 'inputstream.adaptive');
    expect(entries[2].manifestType, 'mpd');
    expect(entries[3].clearKeys?['kid'], 'key');
    expect(entries[4].clearKeys, isEmpty);
    expect(entries[5].drmType, 'com.widevine.alpha');
    expect(entries[5].drmLicenseUrl, 'https://license.test/widevine');
    expect(entries[6].drmType, isNull);
    expect(entries[6].drmLicenseUrl, 'https://license.test/unknown');
  });

  test('parsesDirectivesDrmHeadersAndRelativeStreamForms', () async {
    final entries = await parseContent('''
#EXTM3U
#EXTGRP:News|Sports
#EXTINF:-1 tvg-id="one" tvg-name="One" tvg-logo="http://logo" group-title="News",One
#EXTVLCOPT:http-referrer=http://ref
#WEBPROP:poster=http://poster
#PLAYLIST-TYPE:VOD
#EXT-X-KEY:METHOD=AES-128,KEYFORMAT="com.widevine.alpha",URI="http://license"
#KODIPROP:inputstreamaddon=inputstream.adaptive
#KODIPROP:inputstream.adaptive.manifest_type=mpd
#KODIPROP:inputstream.adaptive.license_type=clearkey
#KODIPROP:inputstream.adaptive.license_key={"kid":"key"}
http://stream/one.m3u8|User-Agent=Agent&Referer=http://ref&Origin=http://origin&Cookie=sid=1&Unknown=x
#EXTINF:-1 group-title="",Two
/relative/two.ts
#EXTINF:-1,Three
#EXTGRP:Misc
./three.mp4
#EXTINF:-1 tvg-name="Fallback"
ignored-without-url
''');
    expect(entries, hasLength(3));
    final first = entries.first;
    expect(first.id, 'one');
    expect(first.sourceUrl, 'http://stream/one.m3u8');
    expect(first.drmType, 'org.w3.clearkey');
    expect(first.manifestType, 'mpd');
    expect(first.metadata, isNotNull);
    expect(first.metadata, contains('urlHeaders'));
    expect(
      entries[1].sourceUrl?.replaceFirst(RegExp(r'^/'), ''),
      'relative/two.ts',
    );
    expect(entries[2].groupTitle, 'Misc');
  });

  test('parsesCategoriesAndHandlesEmptyOrMalformedInputs', () async {
    final file = await playlistFile(
      '#EXTM3U\n#EXTGRP:News\n#EXTINF:-1,Name\nstream.ts',
    );
    expect(await parser.parseChannels(file.path), hasLength(1));
    expect(await parser.parseChannels(null), isEmpty);
    expect(
      (await parser.parseChannels(file.path)).length,
      greaterThanOrEqualTo(1),
    );
  });
}
