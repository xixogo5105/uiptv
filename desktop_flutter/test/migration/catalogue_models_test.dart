import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/m3u_playlist_parser.dart';
import 'package:test/test.dart';

void main() {
  const reader = CatalogueModelReader();
  const channelMetadata = (
    drmType: 'widevine',
    drmLicenseUrl: 'http://license',
    clearKeysJson: '{"kid":"key"}',
    inputStreamAddon: 'inputstream.adaptive',
    manifestType: 'dash',
  );
  const bookmarkMetadata = (
    drmType: 'playready',
    drmLicenseUrl: 'http://bookmark-license',
    clearKeysJson: '{"other":"value"}',
    inputStreamAddon: 'bookmark-addon',
    manifestType: 'hls',
  );

  Account demoAccount({
    AccountAction action = AccountAction.itv,
    Map<String, Object?> settings = const {},
  }) => Account(
    accountName: 'demo',
    dbId: null,
    token: null,
    portalUrl: '',
    action: action,
    cacheEnabled: true,
    providerSettings: settings,
  );

  group('ModelCoverageTest', () {
    test('categoryFromJson_parsesFields_andRejectsInvalidJson', () {
      final category = reader.categoryFromJson('''
{
  "dbId":"7", "accountId":"42", "accountType":"XTREME_API",
  "categoryId":"55", "title":"Movies", "alias":"movies",
  "extraJson":"{}", "activeSub":true, "censored":1
}
''');

      expect(category, (
        dbId: '7',
        accountId: '42',
        accountType: 'XTREME_API',
        categoryId: '55',
        title: 'Movies',
        alias: 'movies',
        extraJson: '{}',
        activeSub: true,
        censored: 1,
      ));
      expect(reader.categoryFromJson('{not-json'), isNull);
    });

    test(
      'channelHelpers_coverJsonParsing_clearKeys_andSeasonEpisodeComparison',
      () {
        final watchedBoolean = reader.channelFromJson('''
{"dbId":"1","channelId":"c1","name":"Season 2 - Episode 9",
 "watched":true,"manifestType":"hls"}
''');
        final watchedString = reader.channelFromJson('''
{"channelId":"c2","name":"Season 4 - Episode 6","watched":"1"}
''');
        final invalid = reader.channelFromJson('{oops');

        final channel = CatalogueChannel(
          channelId: 'c3',
          name: 'Season 3 - Episode 7',
          number: '7',
          command: 'cmd',
          logo: 'logo',
          playbackMetadata: channelMetadata,
        );
        channel.setClearKeys({'kid': 'key'});

        expect(watchedBoolean, isNotNull);
        expect(watchedBoolean?.watched, isTrue);
        expect(watchedBoolean?.playbackMetadata?.manifestType, 'hls');
        expect(watchedString, isNotNull);
        expect(watchedString?.watched, isTrue);
        expect(invalid, isNull);
        expect(channel.clearKeysJson, '{"kid":"key"}');
        expect(channel.compareSeason, 3);
        expect(channel.compareEpisode, 7);

        channel.name = 'not-a-season';
        channel.setClearKeys({});
        expect(channel.compareSeason, 0);
        expect(channel.compareEpisode, 0);
        expect(channel.clearKeysJson, isNull);
      },
    );

    test(
      'playerResponse_copiesDrmMetadata_fromChannelAndBookmark_andClearsOnNull',
      () {
        final account = demoAccount();
        final channel = CatalogueChannel(
          channelId: '',
          name: '',
          playbackMetadata: channelMetadata,
        );
        final bookmark = PlaybackBookmark(playbackMetadata: bookmarkMetadata);
        final response = PlayerResponse('http://stream');

        response.setFromChannel(channel, account);
        expect(response.account, account);
        expect(response.channel, channel);
        expect(response.playbackMetadata, channelMetadata);

        response.setFromBookmark(bookmark, account);
        expect(response.playbackMetadata, bookmarkMetadata);

        response.setFromChannel(null, account);
        expect(response.playbackMetadata, (
          drmType: null,
          drmLicenseUrl: null,
          clearKeysJson: null,
          inputStreamAddon: null,
          manifestType: null,
        ));

        response.setFromBookmark(null, account);
        expect(response.playbackMetadata.drmType, isNull);
        expect(response.url.trim(), isNotEmpty);
      },
    );
  });

  group('SharedCoverageTest', () {
    test('baseJsonToJson_serializesBooleanFieldsAsOneOrZero', () {
      final channel = CatalogueChannel(
        channelId: '10',
        name: 'Demo',
        watched: true,
      );
      final json = channel.toJson();

      expect(json, contains('"channelId":"10"'));
      expect(json, contains('"watched":"1"'));
      expect(channel.toString(), contains('channelId=10'));
    });

    test('episodeInfoAndEpisode_coverFallbackArtwork_andJsonParsing', () {
      final account = demoAccount(
        action: AccountAction.series,
        settings: const {
          'username': 'user',
          'password': 'pass',
          'url': 'http://host',
          'macAddress': '02:00:00:00:00:01',
          'type': 'XTREME_API',
          'm3u8Path': 'http://host/',
        },
      );
      final episode = reader.episodeFromProvider(account, {
        'id': '55',
        'episode_num': '4',
        'title': 'Pilot',
        'container_extension': 'mkv',
        'movie_image': 'http://img/root.jpg',
        'info': {
          'tmdb': '123',
          'overview': 'Plot',
          'durationSeconds': '3600',
          'runtime': '60m',
          'rating_imdb': '8.8',
          'video': {},
          'audio': {},
        },
      });

      expect(episode.id, '55');
      expect(episode.episodeNumber, '4');
      expect(episode.title, 'Pilot');
      expect(episode.info, (
        movieImage: 'http://img/root.jpg',
        tmdbId: '123',
        plot: 'Plot',
        durationSeconds: '3600',
        duration: '60m',
        rating: '8.8',
      ));
      expect(episode.command, 'http://host/series/user/pass/55.mkv');

      final parsed = reader.episodeFromJson('''
{
  "id":"88","episodeNum":"9","title":"Parsed","containerExtension":"mp4",
  "cmd":"http://stream","info":{"movieImage":"http://img/info.jpg"},
  "thumbnail":"http://img/root-ignored.jpg"
}
''');
      expect(parsed, isNotNull);
      expect(parsed?.id, '88');
      expect(parsed?.episodeNumber, '9');
      expect(parsed?.command, 'http://stream');
      expect(parsed?.info.movieImage, 'http://img/info.jpg');
      expect(reader.episodeFromJson('{bad-json'), isNull);
    });

    test('playlistEntryAndBookmark_coverAccessors_andDefaultGroupTitle', () {
      final entry = M3uPlaylistEntry(
        id: '1',
        group: ' ',
        title: 'News',
        sourceUrl: 'http://stream',
        logo: 'logo',
      );
      expect(entry.groupTitle, 'All');
      expect(entry.playlistEntry, 'http://stream');

      entry.playlistEntry = 'http://updated';
      expect(entry.sourceUrl, 'http://updated');

      final bookmark = PlaybackBookmark();
      final channel = CatalogueChannel(
        channelId: '',
        name: '',
        logo: 'http://img/logo.png',
        playbackMetadata: channelMetadata,
      );
      bookmark.setFromChannel(channel);

      expect(bookmark.logo, 'http://img/logo.png');
      expect(bookmark.playbackMetadata, channelMetadata);
    });
  });
}
