import 'dart:convert';

import 'package:desktop_flutter/backend/stalker_catalogue_reader.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> row(String id) => {
    'id': id,
    'name': 'Station $id',
    'number': id,
    'cmd': 'http://example.invalid/$id',
    'cmd_1': '',
    'cmd_2': '',
    'cmd_3': '',
    'logo': '',
    'tv_genre_id': 'provider-category',
    'provider_extra': {'preserved': true},
  };

  group('StalkerCatalogueReaderTest', () {
    test(
      'streamingKeepsProviderMappingAndDeduplicationAndSkipsEnvelopeMetadata',
      () {
        final json = jsonEncode({
          'before': {'escaped': 'quote\\"},]'},
          'js': {
            'data': [row('7'), row('7'), row('8')],
          },
          'after': [
            {
              'nested': ['a,b'],
            },
          ],
        });

        final actual = const StalkerCatalogueReader().read(json);
        expect(actual, hasLength(2));
        expect(actual.map((channel) => channel.channelId), ['7', '8']);
        expect(actual.map((channel) => channel.categoryId), [
          'provider-category',
          'provider-category',
        ]);
        expect(actual.map((channel) => channel.command), [
          'http://example.invalid/7',
          'http://example.invalid/8',
        ]);
        expect(jsonDecode(actual.first.extraJson), {'name': 'Station 7'});
      },
    );

    test('malformedLaterRowDoesNotReturnAPartialCatalogue', () {
      final json = '{"js":{"data":[${jsonEncode(row('1'))},{}]}}';
      expect(
        () => const StalkerCatalogueReader().read(json),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
