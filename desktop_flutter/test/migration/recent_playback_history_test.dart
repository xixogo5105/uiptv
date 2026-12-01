import 'package:desktop_flutter/backend/recent_playback_history_contract.dart';
import 'package:test/test.dart';

void main() {
  group('RecentPlaybackHistoryTest', () {
    test('channelListPlaybackIsReplayableWithoutSavingAFavourite', () {
      final history = RecentPlaybackHistoryContract();
      const channel = RecentPlaybackChannel(
        providerId: 'provider-channel', name: 'News',
        command: 'https://example.test/live', drmType: 'clearkey',
        clearKeysJson: '{"kid":"key"}',
      );
      const category = RecentPlaybackCategory(
        databaseId: '29', providerId: 'provider-category',
      );
      history.recordRecent(
        accountName: 'provider', action: 'itv', channel: channel, category: category,
      );

      expect(history.favourites, isEmpty);
      final recent = history.recentBookmarks.first;
      expect(history.isRecentId(recent.databaseId), isTrue);
      final replay = history.getBookmark(recent.databaseId)!;
      expect(replay.channelId, 'provider-channel');
      expect(replay.command, channel.command);
      expect(replay.channel.clearKeysJson, channel.clearKeysJson);
      expect(replay.category.databaseId, '29');
      expect(replay.channel.providerId, 'provider-channel');
    });

    test('favouriteAndChannelPlaybackShareCountAndUnbookmarkingKeepsHistory', () {
      final history = RecentPlaybackHistoryContract();
      final item = _bookmark(id: 'bookmark-1', channelName: 'One');
      history.recordRecentBookmark(item);
      history.saveFavourite(item);
      history.recordRecentBookmark(item);
      expect(history.recentBookmarks, hasLength(1));
      expect(history.playCount, 2);

      history.removeFavourite(item.databaseId);
      expect(history.favourites, isEmpty);
      expect(history.recentBookmarks.first.channelName, 'One');
      history.saveFavourite(history.recentBookmarks.first);
      history.removeRecentBookmark(item);
      expect(history.recentBookmarks, isEmpty);
      expect(history.favourites, hasLength(1));
    });

    test('identicalProviderIdsStaySeparateAcrossAccountsAndModes', () {
      final history = RecentPlaybackHistoryContract();
      for (final account in ['a', 'b']) {
        for (final action in ['itv', 'vod']) {
          history.recordRecentBookmark(
            _bookmark(id: '$account:$action:same', channelName: action,
                accountName: account, action: action, channelId: 'same'),
          );
        }
      }
      expect(history.recentCount, 4);
    });

    test('removingLegacyFavouritePreservesHistoryWithoutIncrementingCounter', () {
      final history = RecentPlaybackHistoryContract(initialPlayCount: 7);
      final item = _bookmark(id: 'legacy-favourite', channelName: 'Legacy',
          accountName: 'legacy', channelId: 'one');
      history.saveFavourite(item);
      history.removeFavourite(item.databaseId);
      expect(history.recentBookmarks.first.channelName, 'Legacy');
      expect(history.playCount, 7);
    });
  });
}

RecentPlaybackBookmark _bookmark({
  required String id,
  required String channelName,
  String accountName = 'provider',
  String action = 'itv',
  String channelId = 'one',
}) => RecentPlaybackBookmark(
  databaseId: id, accountName: accountName, action: action,
  channelId: channelId, channelName: channelName, command: 'cmd',
  channel: RecentPlaybackChannel(providerId: channelId, name: channelName, command: 'cmd'),
  category: const RecentPlaybackCategory(databaseId: '29', providerId: 'provider-category'),
);
