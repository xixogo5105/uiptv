import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/provider_metadata.dart';
import 'package:test/test.dart';

void main() {
  group('ChannelExtraJsonCompactor', () {
    const compactor = ChannelExtraJsonCompactor();

    test(
      'retainsConsumedFieldsAndTypesButNotCommandsAndProviderInternals',
      () async {
        final policy = File('assets/metadata/channel-extra-fields.properties');
        final channelPolicy = (await policy.readAsLines()).singleWhere(
          (line) => line.startsWith('channel='),
        );
        final fields = channelPolicy.substring('channel='.length).split(',');
        final source = <String, Object?>{
          for (final field in fields) field: 'value-$field',
          'year': 2026,
          'rating': 4.5,
          'category': true,
          'cmd': 'keep-in-column',
          'cmd_1': 'alternate',
          'cmd_2': 'alternate2',
          'cmd_3': 'alternate3',
          'cmds': ['x' * 100000],
          'series': [1, 2],
          'provider_internal': {'huge': 'x' * 100000},
        };

        final compact = decodeObject(compactor.compactObject(source));

        for (final field in fields) {
          final original = source[field];
          if (original is num) {
            expect(compact[field], isA<num>(), reason: field);
          }
          expect(compact[field], original, reason: field);
        }
        for (final field in [
          'cmd',
          'cmd_1',
          'cmd_2',
          'cmd_3',
          'cmds',
          'series',
          'provider_internal',
        ]) {
          expect(compact.containsKey(field), isFalse, reason: field);
        }
        expect(jsonEncode(compact).length, lessThan(2000));
        expect(decodeObject(compactor.compactObject(compact)), compact);
        expect(source['cmd'], 'keep-in-column');
      },
    );

    test('absentNullMalformedAndUnexpectedValuesCannotRestoreRawPayload', () {
      for (final source in [null, '', ' ', 'not-json', '[]', '42', '{bad']) {
        expect(compactor.compactJson(source), '{}', reason: 'Input: $source');
      }
      expect(compactor.compactObject(null), '{}');
      expect(
        compactor.compactObject({
          'plot': null,
          'genre': ['unhandled'],
          'rating': {'unexpected': true},
        }),
        '{}',
      );
    });

    test('m3uIsOpaqueIncludingUnknownNestedOptions', () {
      final options = decodeObject('''
{"tvg-shift":"-2.5","http-user-agent":"Agent","http-referrer":"https://example.test",
 "extvlcopt":{"http-cookie":"cookie","http-referrer":"referrer"},
 "custom":{"array":[1,false,{"unknown":"keep"}]}}
''');
      final source = <String, Object?>{'m3u': options};

      final result = decodeObject(compactor.compactObject(source));

      expect(result, source);
      expect(decodeObject(compactor.compactObject(result)), result);
      (result['m3u'] as Map<String, Object?>)['new'] = true;
      expect(options.containsKey('new'), isFalse);
    });
  });

  group('HtmlEntityDecoder', () {
    test('decodesNumericNamedAndNestedEntitiesForDisplay', () {
      expect(
        decodeProviderHtmlEntities('Women and &#039;s T20 Cricket Highlights'),
        "Women and 's T20 Cricket Highlights",
      );
      expect(decodeProviderHtmlEntities('A &#x1F383; &amp; B'), 'A 🎃 & B');
      expect(
        decodeProviderHtmlEntities('Don&apos;t stop &mdash; now'),
        "Don't stop — now",
      );
      expect(decodeProviderHtmlEntities('A &amp;amp; B'), 'A & B');
    });

    test('preservesMalformedReferencesAndNullValues', () {
      expect(
        decodeProviderHtmlEntities('&#bogus; &#x110000;'),
        '&#bogus; &#x110000;',
      );
      expect(decodeProviderHtmlEntities(null), isNull);
    });
  });

  group('ImageUrlNormalizer', () {
    const account = 'http://example.com:8080/portal.php';

    test('normalizeImageUrl_resolvesRelativeAgainstAccount', () {
      expect(
        normalizeProviderImageUrl('images/poster.jpg', accountUrl: account),
        'http://example.com:8080/images/poster.jpg',
      );
    });

    test('normalizeImageUrl_keepsAbsoluteAndInline', () {
      for (final image in [
        'https://cdn.example.com/poster.jpg',
        'data:image/png;base64,aaaa',
      ]) {
        expect(normalizeProviderImageUrl(image, accountUrl: account), image);
      }
    });

    test(
      'normalizeImageUrl_handlesBlankQuotedProtocolRelativeAndFallbackCases',
      () {
        expect(normalizeProviderImageUrl(null), '');
        expect(normalizeProviderImageUrl(" ' ' "), '');
        expect(
          normalizeProviderImageUrl('blob:https://example.test/id'),
          'blob:https://example.test/id',
        );
        expect(
          normalizeProviderImageUrl('file:/tmp/image.png'),
          'file:/tmp/image.png',
        );
        for (final image in [
          '//cdn.example.test/image.png',
          'cdn.example.test/image.png',
        ]) {
          expect(
            normalizeProviderImageUrl(image),
            'https://cdn.example.test/image.png',
          );
        }

        final localServer = Uri.parse('http://127.0.0.1:9999');
        expect(
          normalizeProviderImageUrl('/root.png', localServerUrl: localServer),
          'http://127.0.0.1:9999/root.png',
        );
        expect(
          normalizeProviderImageUrl(
            'images/poster.jpg',
            localServerUrl: localServer,
          ),
          'http://127.0.0.1:9999/images/poster.jpg',
        );
      },
    );

    test(
      'normalizeImageUrl_usesPortalBeforeAccountUrlAndAddsMissingScheme',
      () {
        const fallback = 'http://fallback.test/base';
        const portal =
            'https://portal.test:8443/stalker_portal/server/load.php';

        expect(
          normalizeProviderImageUrl(
            '"/logo.png"',
            accountUrl: fallback,
            portalUrl: portal,
          ),
          'https://portal.test:8443/logo.png',
        );
        expect(
          normalizeProviderImageUrl(
            "'images/logo.png'",
            accountUrl: fallback,
            portalUrl: portal,
          ),
          'https://portal.test:8443/images/logo.png',
        );
        expect(
          normalizeProviderImageUrl(
            '/logo.png',
            accountUrl: 'hostonly.test/path',
          ),
          'http://hostonly.test/logo.png',
        );
        expect(
          normalizeProviderImageUrl(
            '/logo.png',
            accountUrl: fallback,
            portalUrl: 'http://[bad',
          ),
          'http://fallback.test/logo.png',
        );
      },
    );
  });

  group('EpisodeTitleFormatter', () {
    const formatter = EpisodeTitleFormatter();

    test('localizedUrduGenericTitleIsNotDuplicated', () {
      expect(
        formatter.displayTitle(
          '2',
          '11',
          'دوسرا سیزن - قسط 11',
          languageTag: 'ur-PK',
        ),
        'دوسرا سیزن - گیارہویں قسط',
      );
    });

    test('localizedUrduEpisodeOnlyGenericTitleIsNotDuplicated', () {
      expect(
        formatter.displayTitle('2', '11', 'قسط 11', languageTag: 'ur-PK'),
        'دوسرا سیزن - گیارہویں قسط',
      );
    });

    test('nonGenericTitleIsRetained', () {
      expect(
        formatter.displayTitle(
          '2',
          '11',
          'The One with the Lesbian Wedding',
          languageTag: 'en-US',
        ),
        'Season 2 - Episode 11: The One with the Lesbian Wedding',
      );
    });

    test('genericEpisodePatternsAndLocalizedLabelsAreCollapsed', () {
      for (final title in [
        'Episode 9',
        'ep 9',
        'e9',
        'Season 2 Episode 9',
        'Doosra season qist 9',
      ]) {
        expect(
          formatter.isGenericTitle(title, languageTag: 'en-US'),
          isTrue,
          reason: title,
        );
      }
      expect(formatter.isGenericTitle('قسط 11', languageTag: 'ur-PK'), isTrue);
      expect(
        formatter.isGenericTitle('The Finale', languageTag: 'ur-PK'),
        isFalse,
      );
      expect(
        formatter.displayTitle(
          '2',
          '11',
          'Season 2 - Episode 11',
          languageTag: 'en-US',
        ),
        'Season 2 - Episode 11',
      );
      expect(
        formatter.displayTitle('', '5', '', languageTag: 'en-US'),
        'Season 1 - Episode 5',
      );
    });
  });
}

Map<String, Object?> decodeObject(String value) =>
    jsonDecode(value) as Map<String, Object?>;
