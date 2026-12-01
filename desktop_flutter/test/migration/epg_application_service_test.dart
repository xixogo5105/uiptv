import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/epg_guide.dart';
import 'package:desktop_flutter/backend/epg_time_parser.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 10, 30, 12);
  final epoch = now.millisecondsSinceEpoch;
  const reader = LiveXmltvReader();

  Account account(
    String source, {
    String type = 'M3U8_URL',
    String playlist = '',
  }) => Account(
    accountName: 'Live',
    dbId: 'live-account',
    token: null,
    portalUrl: '',
    action: AccountAction.itv,
    cacheEnabled: true,
    providerSettings: {'type': type, 'epg': source, 'm3u8Path': playlist},
  );

  CatalogueChannel channel({String extraJson = '{"tvg-id":"one"}'}) =>
      CatalogueChannel(
        channelId: 'provider-channel',
        name: 'One HD',
        extraJson: extraJson,
      );

  EpgProgramme programme(String title, int start, int stop) =>
      (title: title, description: '', start: start, stop: stop);

  EpgApplicationService service({
    bool enabled = true,
    String globalSource = '',
    bool legacyPlaybackOnly = true,
    Future<List<EpgProgramme>> Function(Account, CatalogueChannel)? native,
  }) => EpgApplicationService(
    readSettings: () => (
      enabled: enabled,
      globalSource: globalSource,
      legacyPlaybackOnly: legacyPlaybackOnly,
    ),
    now: () => now,
    nativeSchedule: native ?? (_, _) async => [],
  );

  Stream<List<int>> bytes(String source) => Stream.value(utf8.encode(source));

  String xmltvTime(DateTime value) {
    final utc = value.toUtc();
    String twoDigits(int part) => part.toString().padLeft(2, '0');
    return '${utc.year}${twoDigits(utc.month)}${twoDigits(utc.day)}'
        '${twoDigits(utc.hour)}${twoDigits(utc.minute)}${twoDigits(utc.second)} +0000';
  }

  String xml(String title) =>
      '''
<tv>
  <channel id="one"><display-name>One HD</display-name></channel>
  <channel id="other"><display-name>Other</display-name></channel>
  <programme channel="other" start="20261030115900 +0000" stop="20261030130000 +0000"><title>Other programme</title></programme>
  <programme channel="one" start="20261030115900 +0000" stop="20261030130000 +0000"><title>$title</title><desc>Details</desc></programme>
</tv>
''';

  Future<File> tempFile(String name, String content) async {
    final directory = await Directory.systemTemp.createTemp('uiptv-epg-test-');
    addTearDown(() => directory.delete(recursive: true));
    return File.fromUri(directory.uri.resolve(name)).writeAsString(content);
  }

  test(
    'eachExplicitRequestReadsFreshAccountSourceAndRetainsOnlyTheChannel',
    () async {
      final source = await tempFile('guide.xml', xml('First programme'));
      final guide = service();
      final owner = account(source.path);

      expect(
        (await guide.schedule(owner, channel())).first.title,
        'First programme',
      );
      await source.writeAsString(xml('Changed live programme'));

      final updated = await guide.schedule(owner, channel());
      expect(updated, hasLength(1));
      expect(updated.single.title, 'Changed live programme');
    },
  );

  test('readsGzipXmltvSourcesAsStreams', () async {
    final directory = await Directory.systemTemp.createTemp('uiptv-epg-gzip-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('guide.xml.gz'));
    await file.writeAsBytes(gzip.encode(utf8.encode(xml('Compressed guide'))));

    final rows = await service().schedule(account(file.path), channel());

    expect(rows, hasLength(1));
    expect(rows.single.title, 'Compressed guide');
  });

  test(
    'globalSourceAndLegacyPlaybackModeAreIgnoredAndCataloguesNeverFetch',
    () async {
      final file = await tempFile('global.xml', xml('Global programme'));
      final requested = <CatalogueChannel>[];
      final guide = service(
        globalSource: file.path,
        legacyPlaybackOnly: false,
        native: (_, station) async {
          requested.add(station);
          return [];
        },
      );
      final station = channel()..epgNow = programme('Old card data', 1, 2);

      guide.enrichCached([station]);

      expect(station.epgNow, isNull);
      expect(station.epgNext, isNull);
      expect(requested, isEmpty);
      expect(await guide.schedule(account(''), station), isEmpty);
      expect(guide.playbackOnly, isTrue);
      expect(guide.backgroundRefreshEnabled, isFalse);
    },
  );

  test(
    'nativeGuideIsRequestedAgainForEveryExplicitCallWithProviderIdentity',
    () async {
      final owner = account('', type: 'XTREME_API');
      final station = channel();
      final requests = <(Account, CatalogueChannel)>[];
      final guide = service(
        native: (requestedAccount, requestedChannel) async {
          requests.add((requestedAccount, requestedChannel));
          return [programme('Live news', epoch - 1000, epoch + 60000)];
        },
      );

      expect((await guide.schedule(owner, station)).first.title, 'Live news');
      expect((await guide.schedule(owner, station)).first.title, 'Live news');
      expect(requests, [(owner, station), (owner, station)]);
    },
  );

  test('disabledEpgDoesNotOpenSourceOrProvider', () async {
    final file = await tempFile('guide.xml', xml('Would be available'));
    final requests = <CatalogueChannel>[];
    final guide = service(
      enabled: false,
      native: (_, station) async {
        requests.add(station);
        return [programme('Native guide', epoch - 1000, epoch + 60000)];
      },
    );

    expect(await guide.schedule(account('missing.xml'), channel()), isEmpty);
    expect(await guide.schedule(account(file.path), channel()), isEmpty);
    expect(requests, isEmpty);
  });

  test('readerDoesNotGuessBetweenAmbiguousNames', () async {
    final ambiguous = xml('One').replaceFirst(
      '<display-name>Other</display-name>',
      '<display-name>One HD</display-name>',
    );
    expect(
      await reader.read(
        bytes(ambiguous),
        guideId: 'missing',
        channelName: 'One HD',
        now: now,
      ),
      isEmpty,
    );
  });

  test('readerStopsAfterRequestedGuideLimitWithoutReadingTail', () async {
    var readTail = false;
    Stream<List<int>> source() async* {
      yield utf8.encode(
        '<tv><channel id="one"><display-name>One HD</display-name></channel>',
      );
      for (var index = 0; index < 2001; index++) {
        final start = xmltvTime(now.add(Duration(minutes: index + 1)));
        final stop = xmltvTime(now.add(Duration(minutes: index + 2)));
        yield utf8.encode(
          '<programme channel="one" start="$start" stop="$stop">'
          '<title>Programme $index</title></programme>',
        );
      }
      readTail = true;
      yield utf8.encode(
        '<programme channel="one"><title>unneeded tail</title></programme></tv>',
      );
    }

    final programmes = await reader.read(
      source(),
      guideId: 'one',
      channelName: 'One HD',
      now: now,
    );

    expect(programmes, hasLength(2000));
    expect(readTail, isFalse);
  });

  test(
    'sourceParsingGuideIdsAndShiftedProgramsCoverMetadataBranches',
    () async {
      final guide = service();
      final xtream = account('', type: 'XTREME_API');

      expect(guide.parseSources('a, b\nc|d  c'), ['a', 'b', 'c', 'd']);
      expect(guide.parseSources(null), isEmpty);
      expect(
        guide.guideId(
          xtream,
          channel(extraJson: '{"epg_channel_id":"xtreme-id"}'),
        ),
        'xtreme-id',
      );
      expect(
        guide.guideId(
          account(''),
          channel(extraJson: '{"xmltv_id":"xml-id","epg_id":"fallback"}'),
        ),
        'xml-id',
      );
      expect(
        guide.guideId(account(''), channel(extraJson: 'bad-json')),
        'provider-channel',
      );
      expect(guide.guideId(xtream, channel(extraJson: 'bad-json')), '');
      expect(
        await guide.schedule(
          account(''),
          channel(extraJson: '{"m3u":{"tvg-shift":"1.5"}}'),
        ),
        isEmpty,
      );
      expect(
        guide.usable([programme('Specific', epoch - 1000, epoch + 60000)]),
        isTrue,
      );
      expect(
        guide.usable([programme('Specific', epoch - 2000, epoch - 1000)]),
        isFalse,
      );
      expect(guide.usable([programme('News', epoch, epoch + 1000)]), isFalse);
      expect(
        guide.usable([programme('', epoch - 1000, epoch + 1000)]),
        isFalse,
      );
    },
  );

  test('playlistHeaderDiscoveryUsesRelativeAndAbsoluteGuideUrls', () async {
    final playlist = await tempFile(
      'playlist.m3u',
      '#EXTM3U x-tvg-url=guide.xml\n#EXTINF:-1,One\nhttp://stream\n',
    );
    final guide = service();
    final sources = await guide.accountSources(
      account('', type: 'M3U8_LOCAL', playlist: playlist.path),
    );

    expect(sources, hasLength(1));
    expect(sources.single, endsWith('/guide.xml'));
    expect(
      await guide.accountSources(
        account(
          'http://one, http://two',
          type: 'M3U8_LOCAL',
          playlist: playlist.path,
        ),
      ),
      ['http://one', 'http://two'],
    );
  });

  test('liveXmltvReaderKeepsMatchingProgramsAndRejectsStaleEntries', () async {
    const source = '''
<tv>
  <channel id="one"><display-name>One HD</display-name></channel>
  <programme channel="one" start="20261030110000 +0000" stop="20261030130000 +0000"><title>News</title><desc>Details</desc></programme>
  <programme channel="one" start="20261030140000 +0000" stop="20261030150000 +0000"><title>Later</title></programme>
  <programme channel="one" start="20261029100000 +0000" stop="20261029110000 +0000"><title>Old</title></programme>
</tv>
''';
    expect(
      await reader.read(
        bytes(source),
        guideId: 'one',
        channelName: 'One HD',
        now: now,
      ),
      hasLength(2),
    );
    expect(
      await reader.read(
        bytes(source),
        guideId: 'missing',
        channelName: 'Other',
        now: now,
      ),
      isEmpty,
    );
    const ambiguous =
        '<tv><channel id="a"><display-name>One HD</display-name></channel>'
        '<channel id="b"><display-name>One HD</display-name></channel></tv>';
    expect(
      await reader.read(
        bytes(ambiguous),
        guideId: 'missing',
        channelName: 'One HD',
        now: now,
      ),
      isEmpty,
    );
  });

  test(
    'liveXmltvReaderHandlesQualityFallbackMissingStopsAndInvalidWindows',
    () async {
      const source = '''
<tv>
  <channel id="quality"><display-name>News HD</display-name></channel>
  <programme channel="quality" start="20261030110000 +0000"><title><![CDATA[Current <show>]]></title><desc>Nested <b>description</b></desc></programme>
  <programme channel="quality" start="20261030130000 +0000" stop="20261030140000 +0000"><title>Next</title></programme>
  <programme channel="quality" start="20261029100000 +0000" stop="20261029110000 +0000"><title>Too old</title></programme>
  <programme channel="quality" start="20261108100000 +0000" stop="20261108110000 +0000"><title>Too far</title></programme>
  <programme channel="quality" start="20261030150000 +0000" stop="20261030140000 +0000"><title>Already ended</title></programme>
</tv>
''';
      final rows = await reader.read(
        bytes(source),
        guideId: 'missing',
        channelName: 'News 4K',
        now: now,
      );

      expect(rows, hasLength(2));
      expect(rows.first.title, 'Current <show>');
      expect(rows.first.description, 'Nested description');
      expect(
        rows.first.stop,
        DateTime.utc(2026, 10, 30, 13).millisecondsSinceEpoch,
      );
    },
  );

  test('liveXmltvReaderHonoursInterruptAndDisablesExternalEntities', () async {
    await expectLater(
      reader.read(
        bytes('<tv/>'),
        guideId: '',
        channelName: '',
        now: now,
        isCancelled: () => true,
      ),
      throwsA(isA<GuideReadCancelled>()),
    );

    const emptyDocument =
        "<!DOCTYPE tv SYSTEM 'http://example.invalid/unused.dtd'><tv/>";
    expect(
      await reader.read(
        bytes(emptyDocument),
        guideId: '',
        channelName: '',
        now: now,
      ),
      isEmpty,
    );
  });
}
