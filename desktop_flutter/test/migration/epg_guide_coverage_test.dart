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
  const parser = EpgTimeParser();

  EpgProgramme programme(
    String title,
    String description,
    int start,
    int stop,
  ) => (title: title, description: description, start: start, stop: stop);

  group('XmltvParityTest', () {
    test('normalizedNamesMatchAnnotationsSpacingAndCaseWithoutMergingDistinctChannels', () {
      final entry = programme('News', '', 1000, 2000);
      final programmes = {
        'bbc': [entry],
      };
      final guide = XmltvGuide(programmes, {'bbc one': 'bbc'});
      addTearDown(guide.close);

      for (final name in ['BBC One Ⓖ', 'bbcONE', 'BBC-One HD', 'bBc oNe']) {
        expect(guide.forChannel('stream', name), [entry], reason: name);
      }
      expect(guide.forChannel('stream', 'BBC One +1'), isEmpty);
      expect(guide.forChannel('stream', 'BBC One Scotland'), isEmpty);

      final ambiguous = XmltvGuide(programmes, {
        'bbc one': 'bbc',
        'bbcone': 'other',
      });
      addTearDown(ambiguous.close);
      expect(ambiguous.forChannel('stream', 'BBC One Ⓖ'), isEmpty);
      expect(ambiguous.forChannel('bbc', 'BBC One Ⓖ'), [entry]);
    });

    test('sharedFixturePinsDstMissingStopsAndAmbiguousMatching', () async {
      final fixture = File('test/migration/fixtures/epg/parity.xml');
      final guide = await XmltvGuide.read(
        fixture.openRead(),
        DateTime.utc(2026, 10, 25, 0, 45),
      );
      addTearDown(guide.close);

      final programmes = guide.forChannel('bbc', 'other');
      expect(programmes, hasLength(2));
      expect(
        programmes.first.start,
        DateTime.utc(2026, 10, 25, 0, 30).millisecondsSinceEpoch,
      );
      expect(programmes.first.stop, programmes[1].start);
      expect(guide.forChannel('stream', ' BBC  ONE HD '), programmes);
      expect(guide.forChannel('local-row', 'News'), isEmpty);
      expect(guide.forChannel('stream', 'BBC One'), programmes);
    });
  });

  group('EpgCoverageTest', () {
    test('nameRulesNormalizePresentationAndRejectAmbiguousAliases', () {
      final rules = EpgNameRules([
        (token: 'HD', kind: 'quality'),
        (token: 'HD', kind: 'quality'),
        (token: 'Sports', kind: 'annotation'),
        (token: 'UHD', kind: 'quality'),
      ]);

      expect(rules.rules, hasLength(3));
      expect(rules.fingerprint.trim(), isNotEmpty);
      expect(rules.display('  One (Sports)  '), 'one');
      expect(rules.quality('One HD Ⓐ+'), 'one+');
      expect(rules.quality('### Sports'), '');
      expect(rules.aliases({'One HD': '1', 'One UHD': '1'}, quality: true), {
        'one': '1',
      });
      expect(
        rules.aliases({'One HD': '1', 'One UHD': '2'}, quality: true),
        isEmpty,
      );
      expect(rules.aliases({'': '1'}, quality: false), isEmpty);
    });

    test('schedulesDiscardInvalidEntriesAndPreferSpecificSourcePrograms', () {
      const schedules = EpgSchedules();
      expect(schedules.isGenericTitle(null), isTrue);
      expect(schedules.isGenericTitle(' News! '), isTrue);
      expect(schedules.isGenericTitle('The News Hour'), isFalse);

      final invalid = programme('bad', '', 20, 10);
      final generic = programme('News', 'generic', 0, 20);
      final specific = programme('The News Hour', 'specific', 10, 30);
      final later = programme('Late', '', 30, 40);
      expect(
        schedules.normalize([invalid, generic, specific, specific, later]),
        [programme('News', 'generic', 0, 10), specific, later],
      );

      final preferred = schedules.preferSources([
        [generic],
        [specific],
      ]);
      expect(preferred.first.title, 'News');
      expect(preferred[1].title, 'The News Hour');
    });

    test('nativeParserHandlesProviderShapesEncodingsAndTimestampVariants', () {
      final start = now.add(const Duration(minutes: 1));
      final stop = start.add(const Duration(minutes: 1));
      final startSeconds = (start.millisecondsSinceEpoch ~/ 1000).toString();
      final stopSeconds = (stop.millisecondsSinceEpoch ~/ 1000).toString();
      List<EpgProgramme> parse(String? value, {bool encoded = false}) =>
          parser.parseProviderProgrammes(
            value,
            encoded: encoded,
            sourceTimezone: 'UTC',
            channelId: 'ch',
            nowMilliseconds: epoch,
          );

      final plain = jsonEncode({
        'data': [
          {
            'channel_id': 'ch',
            'start_timestamp': startSeconds,
            'duration': 60,
            'title': 'News',
            'description': 'Details',
          },
        ],
      });
      expect(parse(plain).first.title, 'News');
      for (final invalid in [
        null,
        ' ',
        'not-json',
        '{"ch":[]}',
        '{"data":[{"ch_id":"other"}]}',
      ]) {
        expect(parse(invalid), isEmpty, reason: '$invalid');
      }

      final encoded = jsonEncode({
        'js': {
          'epg_listings': [
            {
              'ch_id': 'ch',
              'start': start.toIso8601String(),
              'stop': stop.toIso8601String(),
              'title': base64Encode(utf8.encode('Encoded')),
            },
          ],
        },
      });
      expect(parse(encoded, encoded: true).first.title, 'Encoded');
      expect(parser.providerTime(null, 'UTC'), 0);
      expect(parser.providerTime('bad', 'UTC'), 0);
      for (final timestamp in [
        startSeconds,
        stopSeconds,
        '2025-01-01T00:00:00Z',
        '2025-01-01 00:00:00+01:00',
        '2025-01-01 00:00:00',
      ]) {
        expect(
          parser.providerTime(timestamp, 'UTC'),
          greaterThan(0),
          reason: timestamp,
        );
      }
    });

    test(
      'xmltvReaderNormalizesNamesIconsAndOverlappingProgrammeEnds',
      () async {
        const xml = '''
<tv>
  <channel id="one"><display-name>One HD (1080p)</display-name><icon src=" https://img/one "/></channel>
  <channel id="two"><display-name>One HD</display-name></channel>
  <programme channel="one" start="20261030115900 +0000" stop="20261030120100 +0000"><title>First</title><desc>A</desc></programme>
  <programme channel="one" start="20261030120100 +0000"><title>Second</title></programme>
  <programme channel="one" start="20261030120200 +0000"><title>Third</title></programme>
  <programme channel="two" start="20261030120000 +0000" stop="20261030120100 +0000"><title>Ambiguous</title></programme>
</tv>
''';
        final guide = await XmltvGuide.read(
          Stream.value(utf8.encode(xml)),
          now,
        );
        addTearDown(guide.close);

        expect(guide.forChannel('one', 'ignored'), hasLength(2));
        expect(guide.forChannel(null, 'One HD'), hasLength(1));
        expect(guide.icons['one'], contains('https://img/one'));
        expect(guide.estimatedBytes, greaterThan(0));
        expect(XmltvGuide.normalizeQuality('One HD (1080p)'), 'one');
        expect(XmltvGuide.normalizeIdentifier(' One.HD/in '), 'onehdin');
        expect(
          XmltvGuide.normalizeDisplayName('One HD (1080p) [geo-blocked]'),
          'one hd',
        );
        expect(parser.xmltvTime('bad'), isNull);
        expect(parser.xmltvTime('202501010000 +0100'), isNotNull);
      },
    );

    test(
      'nativeScheduleGuardsInvalidAccountsAndUsesStalkerAndXtremeActions',
      () async {
        Account owner(String type, {String? token}) => Account(
          accountName: 'Guide',
          dbId: null,
          token: token,
          portalUrl: '',
          action: AccountAction.itv,
          cacheEnabled: true,
          providerSettings: {'type': type},
        );
        final stalker = owner('STALKER_PORTAL', token: 'fixture-token');
        final xtream = owner('XTREME_API');
        final invalid = owner('M3U8_URL');
        final channel = CatalogueChannel(channelId: 'channel', name: '');
        final body = jsonEncode({
          'data': [
            {
              'ch_id': 'channel',
              'start_timestamp': ((epoch + 1000) ~/ 1000).toString(),
              'duration': 60,
              'title': 'Specific programme',
            },
          ],
        });
        var settingsReads = 0;
        final guide = NativeEpgSchedule(
          isEnabled: () {
            settingsReads++;
            return true;
          },
          now: () => now,
          fetchStalker: (_, _) async => [body],
          fetchXtream: (account, action, id) async {
            expect(account, same(xtream));
            expect(action, 'get_simple_data_table');
            expect(id, 'channel');
            return body;
          },
        );

        expect(await guide.schedule(stalker, channel), isNotEmpty);
        expect(await guide.schedule(xtream, channel), isNotEmpty);
        expect(await guide.schedule(null, channel), isEmpty);
        expect(await guide.schedule(invalid, channel), isEmpty);
        expect(settingsReads, greaterThan(0));

        final stalkerFallback = NativeEpgSchedule(
          isEnabled: () => true,
          now: () => now,
          fetchStalker: (_, _) async => ['', body],
          fetchXtream: (_, _, _) async => '',
        );
        expect(await stalkerFallback.schedule(stalker, channel), isNotEmpty);
      },
    );
  });
}
