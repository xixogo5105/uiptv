import 'dart:io';

import 'package:desktop_flutter/backend/m3u_playlist_parser.dart';
import 'package:desktop_flutter/backend/m3u_playlist_parser_edge_contract.dart';
import 'package:test/test.dart';

void main() {
  const edge = M3uPlaylistParserEdgeContract();
  const parser = M3uPlaylistParser();

  group('M3U8ParserTest private-helper replacement contracts', () {
    test('privateParserBranchesCoverErrorsAndLowLevelHelpers', () {
      expect(edge.categoriesAfterReadFailure(), contains('All'));
      expect(edge.processCategoryLineSafely('#EXTINF:-1 group-title="Bad",Bad', []), isFalse);
      expect(edge.parseTitle('#EXTINF:-1 group-title="NoTitle",'), '');
      expect(edge.parseDrmType('#EXT-X-KEY:KEYFORMAT="other"'), isNull);
      expect(edge.parseClearKeys(''), isEmpty);
      expect(edge.normalizePotentialUrl(''), '');
      expect(edge.isLikelyStreamUrl(''), isFalse);
      expect(edge.isLikelyStreamUrl('# comment'), isFalse);
      expect(edge.isLikelyStreamUrl('folder/channel'), isTrue);
      expect(edge.isLikelyStreamUrl('plain text'), isFalse);
      expect(edge.effectiveGroupTitles(null), ['Uncategorized']);
      expect(edge.buildCategoryEntry('id', ''), isNull);
    });

    test('privateParserHelpersCoverUrlFormsAndClearKeyFallbacks', () {
      expect(
        edge.normalizePotentialUrl(r' https\u003a\u002f\u002fhost\u002fpath\u003fa=1\u0026b=2 '),
        'https://host/path?a=1&b=2',
      );
      for (final source in [
        '//host/live', '/live.ts', './live.ts', '../live.ts',
        r'C:\\media\\live.ts', 'live.aac',
      ]) {
        expect(edge.isLikelyStreamUrl(source), isTrue, reason: source);
      }
      expect(edge.parseClearKeys('kid:key;other:value:with:colon;second:two'), {
        'kid': 'key', 'second': 'two',
      });
      expect(edge.parseClearKeys('{bad};kid:key'), {'kid': 'key'});
      expect(edge.parseDrmType('#EXT-X-KEY:METHOD=AES-128'), isNull);
      expect(edge.normalizeLicenseType('unknown', null), isNull);
      expect(edge.normalizeLicenseType('com.widevine.alpha', null), 'com.widevine.alpha');
      expect(edge.normalizeLicenseType('com.clearkey.alpha', null), 'org.w3.clearkey');
    });

    test('uriAndConsumerEntryPointsCoverLocalAndNullConsumerBranches', () async {
      final directory = await Directory.systemTemp.createTemp('uiptv-m3u-uri-');
      addTearDown(() => directory.delete(recursive: true));
      final file = await File('${directory.path}/list.m3u').writeAsString('''
#EXTM3U
#EXTINF:-1 group-title="Local",Local Channel
local/live.ts
''');

      final channels = await parser.parseChannels(file.uri.toString());
      final categories = await parser.parseCategories(file.path);
      expect(channels, hasLength(1));
      expect(categories.map((entry) => entry.groupTitle), contains('Local'));
      // Dart streams replace Java's nullable Consumer callback. Listening and
      // cancelling exercises the same source-opening path without a listener body.
      final subscription = parser.streamChannels(file.path).listen((_) {});
      await subscription.cancel();
    });

    test('coversSourceAndEntryParserBoundaryBranches', () {
      expect(edge.isHttpUri(null), isFalse);
      expect(edge.isHttpUri('HTTP://example.test/list.m3u'), isTrue);
      expect(edge.isHttpSource('  '), isFalse);
      expect(edge.isHttpSource('HTTPS://example.test/list.m3u'), isTrue);
      expect(edge.normalizeSource(null), '');
      expect(() => edge.openUriReader(null), throwsA(isA<ArgumentError>()));
      expect(edge.parseEntryLines([
        'comment before any entry',
        '#EXTINF:-1 group-title="News",Pending',
        '# comment',
      ]), isEmpty);
      final entries = edge.parseEntryLines([
        '#EXTINF:-1 group-title="News",Complete',
        'https://example.test/complete.m3u8',
      ]);
      expect(entries, hasLength(1));
      expect(entries.single.title, 'Complete');
    });
  });
}
