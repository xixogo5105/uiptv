import 'dart:convert';

import 'package:desktop_flutter/backend/compact_channel_import_contract.dart';
import 'package:test/test.dart';

void main() {
  group('CompactChannelImportTest', () {
    test('liveReloadPersistsCompactMetadataWithoutChangingDedicatedPlaybackColumns', () {
      const importer = CompactChannelImportContract();
      final row = _row();
      final channel = importer.parseLiveChannel(row);
      expect(channel.categoryId, 'genre');
      importer.saveChannels(accountId: 'compact-import-id', categoryId: 'cat-db', channels: [channel]);
      var saved = importer.channelsForCategory('cat-db').first;
      expect(saved.channelId, 'provider-7');
      expect(saved.name, 'Station');
      expect(saved.command, 'http://example.test/live');
      expect(saved.alternateCommands, ['alternate1', 'alternate2', 'alternate3']);
      expect(saved.logo, 'http://example.test/logo');
      _expectCompact(saved);
      expect(jsonDecode(saved.extraJson)['xmltv_id'], 'guide7');

      importer.clearCache('compact-import-id');
      final reloaded = importer.parseLiveChannel(_row());
      importer.saveChannels(accountId: 'compact-import-id', categoryId: 'cat-db', channels: [reloaded]);
      expect(importer.channelCountForAccount('compact-import-id'), 1);
      _expectCompact(importer.channelsForCategory('cat-db').first);
    });

    test('vodAndExpandedSeriesKeepMetadataAndLogoFallbackWithoutRepeatedParentPayload', () {
      const importer = CompactChannelImportContract();
      final provider = _row()..['screenshot_uri'] = 'http://example.test/vod-image';
      final vod = importer.parseVodChannels('vod', provider).first;
      expect(vod.logo, 'http://example.test/vod-image');
      expect(importer.resolveVodMetadata(vod).plot, 'A plot');
      _expectCompact(vod);

      provider['series'] = ['episode-1', 'episode-2'];
      final episodes = importer.parseVodChannels('series', provider);
      expect(episodes, hasLength(2));
      expect(episodes.map((episode) => episode.channelId), ['episode-1', 'episode-2']);
      for (final episode in episodes) {
        expect(episode.command, 'http://example.test/live');
        expect(episode.logo, 'http://example.test/vod-image');
        _expectCompact(episode);
        expect((jsonDecode(episode.extraJson) as Map<String, dynamic>).containsKey('series'), isFalse);
      }
    });

    test('xtremeCatalogueKeepsEpgImagesAndMetadataAndGeneratedCommands', () {
      const importer = CompactChannelImportContract();
      final row = _row()
        ..['stream_id'] = '42'
        ..['category_id'] = 'cat'
        ..['epg_channel_id'] = 'guide42'
        ..['container_extension'] = 'ts';
      final channel = importer.parseXtremeCatalogueRow(row);
      expect(channel.channelId, '42');
      expect(channel.categoryId, 'cat');
      expect(channel.command, contains('42'));
      expect(channel.logo, 'http://example.test/alternate-logo');
      expect(jsonDecode(channel.extraJson)['epg_channel_id'], 'guide42');
      _expectCompact(channel);
    });
  });
}

Map<String, Object?> _row() => {
  'id': 'provider-7', 'name': 'Station', 'number': '7',
  'cmd': 'http://example.test/live', 'cmd_1': 'alternate1',
  'cmd_2': 'alternate2', 'cmd_3': 'alternate3',
  'logo': 'http://example.test/logo', 'tv_genre_id': 'genre',
  'xmltv_id': 'guide7', 'genre_name': 'News',
  'stream_icon': 'http://example.test/alternate-logo',
  'plot': 'A plot', 'release_date': '2026', 'rating': '8', 'duration': '60',
  'cmds': [{'url': 'ignored'}], 'unknown': List.filled(50000, 'x').join(),
};

void _expectCompact(ImportedChannel channel) {
  final json = jsonDecode(channel.extraJson) as Map<String, dynamic>;
  for (final key in ['cmds', 'cmd', 'cmd_1', 'cmd_2', 'cmd_3', 'unknown']) {
    expect(json.containsKey(key), isFalse, reason: key);
  }
  expect(channel.extraJson.length, lessThan(1500));
}
