import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/playback_selection_store.dart';
import 'package:test/test.dart';

void main() {
  group('DesktopPlaybackSelectionStoreTest', () {
    test('resolvesOpaqueSelectionOnlyForItsAccountAndCategory', () {
      final channel = CatalogueChannel(
        channelId: 'provider-channel-id',
        name: 'Private channel',
        command: 'https://provider.test/private-stream',
      );
      const store = DesktopPlaybackSelectionStore();
      final selectionId = store.register(
        'account-db-id',
        'category-db-id',
        channel,
      );

      expect(selectionId.trim(), isNotEmpty);
      expect(
        store.resolve(selectionId, 'account-db-id', 'category-db-id'),
        same(channel),
      );
      expect(
        store.resolve(selectionId, 'other-account', 'category-db-id'),
        isNull,
      );
      expect(
        store.resolve(selectionId, 'account-db-id', 'other-category'),
        isNull,
      );
    });
  });

  group('DesktopWatchingNowPlaybackStoreTest', () {
    final row = (
      accountId: 'account-row',
      accountName: 'Main',
      accountType: 'XTREME_API',
      categoryId: 'provider-category',
      categoryDbId: 'category-row',
      seriesId: 'provider-series',
      episodeId: 'last-episode',
      episodeName: 'Episode 1',
      season: '1',
      episodeNumber: '1',
      episodeNum: 1,
      seriesTitle: 'Series',
      seriesPoster: '',
      updatedAt: 1,
    );

    test('episodePlaybackReferenceKeepsEpisodeDataServerSide', () {
      const store = DesktopWatchingNowPlaybackStore();
      final seriesSelection = store.resolve(store.registerSeries(row));
      expect(seriesSelection, isNotNull);

      final episode = CatalogueChannel(
        channelId: 'provider-episode',
        name: 'Episode 2',
        season: '2',
        episodeNumber: '3',
        command: 'https://provider.test/private-command',
      );
      final playbackId = store.registerEpisode(seriesSelection, episode);
      final resolved = store.resolve(playbackId);

      expect(resolved, isNotNull);
      expect(resolved!.accountId, 'account-row');
      expect(resolved.categoryId, 'provider-category');
      expect(resolved.categoryDbId, 'category-row');
      expect(resolved.seriesId, 'provider-series');
      expect(resolved.episodeId, 'provider-episode');
      expect(resolved.mode, 'series');
      expect(resolved.channel!.command, contains('private-command'));
    });

    test('episodeReferenceCannotBeCreatedFromNonSeriesOrMissingEpisode', () {
      const store = DesktopWatchingNowPlaybackStore();
      final seriesSelection = store.resolve(store.registerSeries(row));
      final missingId = CatalogueChannel(channelId: '', name: 'No ID');

      expect(store.registerEpisode(seriesSelection, missingId), '');
      expect(
        store.registerEpisode(
          store.resolve('missing'),
          CatalogueChannel(channelId: 'id', name: 'Episode'),
        ),
        '',
      );
    });
  });
}
