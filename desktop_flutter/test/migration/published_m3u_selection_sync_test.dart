import 'package:desktop_flutter/backend/published_m3u_selection_sync.dart';
import 'package:test/test.dart';

void main() {
  test('PublishedM3uSelectionSyncTest syncConfiguration_remapsPublishedM3uSelectionToTargetAccountIdsWhenIdsDiffer', () {
    const bookmarksPlaylistAccountId = '__bookmarks__';
    final source = PublishedM3uSelectionSnapshot(
      accounts: const {'100': 'Sky UK'},
      publishedAccountIds: const ['100', bookmarksPlaylistAccountId],
      categories: const [
        PublishedM3uCategorySelection(
          accountId: '100',
          categoryName: 'Sports',
          selected: false,
        ),
      ],
      channels: const [
        PublishedM3uChannelSelection(
          accountId: '100',
          categoryName: 'Sports',
          channelId: 'channel-1',
          selected: true,
        ),
      ],
    );
    final target = PublishedM3uSelectionSnapshot(
      accounts: const {'9001': 'Sky UK'},
    );

    const DatabaseSyncService().syncDatabases(
      source: source,
      target: target,
      includeConfiguration: true,
      includeExternalPlayerPaths: false,
    );

    final targetSkyUkId = target.accountIdByName('Sky UK')!;
    expect(target.hasPublishedSelection(targetSkyUkId), isTrue);
    expect(target.hasPublishedSelection(bookmarksPlaylistAccountId), isTrue);
    expect(target.hasCategorySelection(targetSkyUkId, 'Sports', false), isTrue);
    expect(
      target.hasChannelSelection(targetSkyUkId, 'Sports', 'channel-1', true),
      isTrue,
    );
    expect(target.publishedAccountIds, hasLength(2));
  });
}
