import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/xtreme_catalogue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const catalogue = XtremeCatalogue();

  Account providerAccount({
    AccountAction action = AccountAction.itv,
    String url = 'http://provider.test',
    String m3u8Path = '',
    String username = 'user',
    String password = 'pass',
  }) => Account(
    accountName: 'Fixture',
    dbId: null,
    token: null,
    portalUrl: '',
    action: action,
    cacheEnabled: true,
    providerSettings: {
      'url': url,
      'm3u8Path': m3u8Path,
      'username': username,
      'password': password,
    },
  );

  Account readerAccount() => providerAccount(
    url: 'http://example.invalid/',
    username: 'fixture',
    password: 'fixture',
  );

  Stream<String> input(String value) => Stream.value(value);

  group('XtremeCatalogueReaderTest', () {
    test('preservesProviderIdentityAndCategory', () async {
      final result = await catalogue.read(
        input('[{"stream_id":42,"category_id":7,"name":"News"}]'),
        readerAccount(),
      );

      expect(result.first.channelId, '42');
      expect(result.first.categoryId, '7');
    });

    test(
      'keepsEscapedJsonStringsAndNestedValuesAcrossChunkBoundaries',
      () async {
        final first = jsonEncode({
          'stream_id': '1',
          'category_id': 'news',
          'name': 'News, "North {South}" \\ live',
          'metadata': {
            'nested': [
              1,
              {'value': 'text, with } brackets'},
            ],
          },
        });
        final second = jsonEncode({'stream_id': '2', 'name': 'Second'});
        final payload = '[$first,$second]';
        final escapedQuote = payload.indexOf(r'\"') + 1;
        final result = await catalogue.read(
          Stream.fromIterable([
            payload.substring(0, escapedQuote),
            payload.substring(escapedQuote),
          ]),
          readerAccount(),
        );

        expect(result, hasLength(2));
        expect(result.first.name, 'News, "North {South}" \\ live');
        expect(result.last.name, 'Second');
      },
    );

    test('streamsCatalogueLargerThanFormer16MillionCharacterCap', () async {
      Iterable<String> segments() sync* {
        final metadata = 'x' * 9000;
        final row =
            '{"stream_id":42,"category_id":7,"name":"News","metadata":"$metadata"}';
        yield '[';
        for (var index = 0; index < 2000; index++) {
          if (index > 0) yield ',';
          yield row;
        }
        yield ']';
      }

      final result = await catalogue.read(
        Stream.fromIterable(segments()),
        readerAccount(),
      );

      expect(result, hasLength(2000));
    });

    test(
      'rejectsTruncatedCatalogueInsteadOfReturningPartialChannels',
      () async {
        await expectLater(
          catalogue.read(
            input('[{"stream_id":42,"name":"News"},'),
            readerAccount(),
          ),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test('rejectsProviderErrorObjectAndTrailingGarbage', () async {
      for (final payload in ['{"error":"denied"}', '[]garbage']) {
        await expectLater(
          catalogue.read(input(payload), readerAccount()),
          throwsA(isA<FormatException>()),
        );
      }
    });
  });

  group('XtremeApiParserCoverageTest', () {
    test('streamsChannelArraysInBatchesAndHonoursCancellation', () async {
      final account = providerAccount();
      const payload = '''
[{"stream_id":"1","name":"One","category_id":"news","stream_icon":"logo"},
 {"stream_id":"2","name":"Two","category_id":"news"}]
''';
      final batches = <List<XtremeChannel>>[];

      final channels = await catalogue.read(
        input(payload),
        account,
        onBatch: batches.add,
        isCancelled: () => false,
      );

      expect(channels, hasLength(2));
      expect(batches, hasLength(1));
      expect(batches.single, hasLength(2));
      expect(channels.first.command, 'http://provider.test/user/pass/1');
      expect(channels.first.categoryId, 'news');
      expect(await catalogue.read(input('[]'), account), isEmpty);
      await expectLater(
        catalogue.read(input(payload), account, isCancelled: () => true),
        throwsA(isA<CatalogueReadCancelled>()),
      );
      await expectLater(
        catalogue.read(input('{}'), account),
        throwsA(isA<FormatException>()),
      );
    });

    test('deliversEachFullBatchBeforeRequestingMoreInput', () async {
      final controller = StreamController<String>();
      final firstBatch = Completer<List<XtremeChannel>>();
      final batches = <List<XtremeChannel>>[];
      final rowsFuture = catalogue.read(
        controller.stream,
        readerAccount(),
        onBatch: (batch) {
          batches.add(batch);
          if (!firstBatch.isCompleted) firstBatch.complete(batch);
        },
      );
      final inputRows = List<String>.generate(
        250,
        (index) => '{"stream_id":"$index","name":"Channel $index"}',
      );
      controller.add('[${inputRows.join(',')},');
      final delivered = await firstBatch.future.timeout(
        const Duration(seconds: 2),
      );
      controller.add('{"stream_id":"tail","name":"Tail"}]');
      await controller.close();
      final rows = await rowsFuture;

      expect(rows, hasLength(251));
      expect(delivered, hasLength(250));
      expect(batches, hasLength(2));
      expect(batches.first, hasLength(250));
      expect(batches.last.single.channelId, 'tail');
    });

    test(
      'parsesCategoriesChannelsEpisodesAndRetriesAlternativeBaseUrls',
      () async {
        final account = providerAccount(
          m3u8Path: 'provider.test/path',
          url: 'http://fallback.test/root/player_api.php',
        );
        final client = MockClient((request) async {
          expect(request.method, 'GET');
          if (request.url.host == 'provider.test') {
            return http.Response('not found', 404);
          }
          if (request.url.queryParameters['action'] == 'get_short_epg') {
            return http.Response('ok', 200);
          }
          if (request.url.queryParameters['action'] == 'get_live_categories') {
            return http.Response(
              '[{"category_id":"1","category_name":"News"},'
              '{"category_id":"2","category_name":"LIVE | &#127875; Halloween Movies"}]',
              200,
            );
          }
          return http.Response(
            '[{"stream_id":"7","name":"News&#039;s","category_id":"1"}]',
            200,
          );
        });
        addTearDown(client.close);

        final categories = await catalogue.categories(account, client);
        expect(categories.first, 'News');
        expect(categories[1], 'LIVE | 🎃 Halloween Movies');
        final channels = await catalogue.channels(
          account,
          client,
          categoryId: '1',
          isCancelled: () => false,
        );
        expect(channels.first.channelId, '7');
        expect(channels.first.name, "News's");
        expect(channels.first.command, 'http://provider.test/path/user/pass/7');
        expect(
          await catalogue.fetchEpg(account, 'get_short_epg', '7', client),
          'ok',
        );
        await expectLater(
          catalogue.fetchEpg(account, 'unsupported', '7', client),
          throwsA(isA<IOException>()),
        );
        await expectLater(
          catalogue.channels(providerAccount(url: ''), client),
          throwsA(isA<IOException>()),
        );
      },
    );

    test('actionSpecificUrlsAndEpisodePayloadsCoverParserBranches', () {
      for (final action in AccountAction.values) {
        final result = catalogue.streamUrl(
          providerAccount(action: action),
          '42',
          'mp4',
        );
        expect(result, contains('42'));
        if (action == AccountAction.vod) expect(result, contains('/movie/'));
        if (action == AccountAction.series) {
          expect(result, contains('/series/'));
        }
      }
      expect(
        catalogue.normalizeBaseUrl('provider.test'),
        'http://provider.test/',
      );
      expect(
        catalogue.normalizeBaseUrl('http://provider.test/player_api.php'),
        'http://provider.test/',
      );
      expect(catalogue.normalizeBaseUrl(' '), '');
      expect(
        catalogue.accountBaseUrl(providerAccount()),
        'http://provider.test/',
      );
      expect(catalogue.hasMoreBaseUrlCandidates(['one'], 0), isFalse);
      expect(catalogue.hasMoreBaseUrlCandidates(['one', 'two'], 0), isTrue);
      final account = providerAccount(action: AccountAction.series);
      final episodes = catalogue.episodeTitles(
        '{"info":{"name":"Show"},"episodes":{"1":[{"id":"ep-1","title":"Pilot",'
        '"season":"1","episode_num":"1"}],"2":[]}}',
        account,
      );
      expect(episodes, hasLength(1));
      expect(episodes.first, 'Pilot');
      expect(catalogue.episodeTitles('{}', account), isEmpty);
      final rows = catalogue.parseEpisodeRows(
        '{"episodes":{"2":[{"id":"ep-2","title":"Second episode",'
        '"episode_num":2,"container_extension":"mkv",'
        '"info":{"movie_image":"still.jpg","plot":"Episode plot",'
        '"rating":"7.5"}}]}}',
        account,
      );
      expect(rows, hasLength(1));
      expect(rows.single['channelId'], 'ep-2');
      expect(rows.single['season'], '2');
      expect(rows.single['episodeNum'], '2');
      expect(rows.single['cmd'], contains('/series/'));
      expect(rows.single['cmd'], endsWith('/ep-2.mkv'));
      expect(rows.single['logo'], 'still.jpg');
      expect(rows.single['description'], 'Episode plot');
      expect(rows.single['rating'], '7.5');
    });
  });
}
