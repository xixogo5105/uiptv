import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/desktop_api_dtos.dart';
import 'package:test/test.dart';

void main() {
  const encoder = DesktopApiDtos();

  PlaybackBookmark savedBookmark(String command, {String? logo}) =>
      PlaybackBookmark(
        dbId: 'local-favourite',
        accountName: 'Provider account',
        categoryName: 'News',
        channelId: 'provider-channel',
        channelName: 'Station',
        command: command,
        portalUrl: 'https://provider.test',
        categoryId: 'provider-category',
        storedLogo: logo,
      );

  test('channelDtoExposesLocalIdAndDisplayFieldsWithoutProviderCommands', () {
    final channel = CatalogueChannel(
      channelId: 'provider-channel-id',
      dbId: 'local-channel-row',
      categoryId: 'provider-category-id',
      name: 'News',
      command: 'https://provider.test/live/user/password/123',
      extraJson: '{"private":"value"}',
      playbackMetadata: const (
        drmType: null,
        drmLicenseUrl: 'https://provider.test/license',
        clearKeysJson: null,
        inputStreamAddon: null,
        manifestType: null,
      ),
    );

    final dto = encoder.channel(channel);

    expect(dto['dbId'], 'local-channel-row');
    expect(dto['name'], 'News');
    for (final field in [
      'channelId',
      'categoryId',
      'cmd',
      'extraJson',
      'drmLicenseUrl',
    ]) {
      expect(dto, isNot(contains(field)), reason: field);
    }
  });

  test('uncachedChannelDtoExposesOnlyOpaquePlaybackReference', () {
    final channel = CatalogueChannel(
      channelId: 'provider-channel-id',
      name: '',
      command: 'https://provider.test/live/user/password/stream.m3u8',
    );

    final dto = encoder.channel(
      channel,
      playbackId: 'opaque-playback-reference',
    );

    expect(dto['dbId'], '');
    expect(dto['playbackId'], 'opaque-playback-reference');
    expect(dto, isNot(contains('channelId')));
    expect(dto, isNot(contains('cmd')));
  });

  test('bookmarkDtoExposesDisplayFieldsWithoutStoredStreamDetails', () {
    final bookmark = savedBookmark(
      'https://provider.test/live/user/password/stream.m3u8',
      logo: 'https://images.test/logo.png',
    );

    final dto = encoder.bookmark(bookmark);

    expect(dto['dbId'], 'local-favourite');
    expect(dto['channelName'], 'Station');
    expect(dto['accountName'], 'Provider account');
    expect(dto['playable'], isTrue);
    for (final field in ['channelId', 'cmd', 'serverPortalUrl']) {
      expect(dto, isNot(contains(field)), reason: field);
    }
  });

  test('bookmarkDtoMarksBlankCommandsAsNotPlayable', () {
    expect(encoder.bookmark(savedBookmark(''))['playable'], isFalse);
  });

  test('watchingEpisodeDtoExposesOnlyDisplayDataAndOpaquePlaybackId', () {
    final episode = CatalogueChannel(
      channelId: 'provider-episode-id',
      categoryId: 'provider-category-id',
      name: 'Episode 3',
      command: 'https://provider.test/live/user/password/episode',
      season: '2',
      episodeNumber: '3',
      logo: 'https://images.test/episode.png',
    );

    final dto = encoder.watchingEpisode(episode, 'opaque-episode-reference');

    expect(dto['title'], 'Episode 3');
    expect(dto['season'], '2');
    expect(dto['episodeNum'], '3');
    expect(dto['playbackId'], 'opaque-episode-reference');
    for (final field in ['channelId', 'categoryId', 'cmd']) {
      expect(dto, isNot(contains(field)), reason: field);
    }
  });
}
