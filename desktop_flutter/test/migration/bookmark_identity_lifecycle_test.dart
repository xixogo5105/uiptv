import 'package:desktop_flutter/backend/bookmark_identity_lifecycle.dart';
import 'package:test/test.dart';

void main() {
  const lifecycle = BookmarkIdentityLifecycle();

  test('accountUpdateAndCacheClearPreserveBookmarkProviderIdentitySnapshotsAndHistory', () {
    final bookmark = _bookmark();
    final recent = _bookmark();
    final state = BookmarkLifecycleState(
      accounts: [
        BookmarkLifecycleAccount(
          dbId: 'account-1',
          accountName: 'before',
          username: 'old',
        ),
      ],
      bookmarks: [bookmark],
      recentPlaybacks: [recent],
      bookmarkOrders: const [
        BookmarkOrderRecord(channelId: 'provider-channel'),
      ],
      playHistory: [recent],
      categories: const ['user-category'],
      cachedCategories: const ['old-cache-category'],
      cachedChannels: const ['provider-channel'],
    );

    lifecycle.updateAccountAndClearCache(state, 'account-1', 'updated');

    expect(state.accounts, hasLength(1));
    expect(state.accounts.single.dbId, 'account-1');
    expect(state.accounts.single.username, 'updated');
    expect(state.bookmarks, hasLength(1));
    expect(state.bookmarks.single.accountName, 'before');
    expect(state.bookmarks.single.channelId, 'provider-channel');
    expect(state.bookmarks.single.channelJson, bookmark.channelJson);
    expect(state.recentPlaybacks.single.accountName, 'before');
    expect(state.cachedCategories, isEmpty);
    expect(state.cachedChannels, isEmpty);

    lifecycle.deleteAccount(state, 'account-1');
    expect(state.bookmarks, isEmpty);
    expect(state.bookmarkOrders, isEmpty);
    expect(state.playHistory, isEmpty);
  });

  test('deletingByBookmarkIdentityAlsoDeletesOrderRows', () {
    final state = BookmarkLifecycleState(
      accounts: [],
      bookmarks: [_bookmark()],
      recentPlaybacks: [],
      bookmarkOrders: const [
        BookmarkOrderRecord(channelId: 'provider-channel'),
      ],
      playHistory: [],
      categories: [],
      cachedCategories: [],
      cachedChannels: [],
    );

    lifecycle.deleteBookmarkByIdentity(state, 'before', 'provider-channel');

    expect(state.bookmarkOrders, isEmpty);
    expect(state.bookmarks, isEmpty);
  });

  test('failedBookmarkDeleteRollsBackOrderDeleteAndStopsAccountDeletion', () {
    final state = BookmarkLifecycleState(
      accounts: [
        BookmarkLifecycleAccount(
          dbId: 'account-1',
          accountName: 'protected',
          username: '',
        ),
      ],
      bookmarks: [_bookmark(accountName: 'protected')],
      recentPlaybacks: [],
      bookmarkOrders: const [
        BookmarkOrderRecord(channelId: 'provider-channel'),
      ],
      playHistory: [],
      categories: [],
      cachedCategories: [],
      cachedChannels: [],
      rejectBookmarkDelete: true,
    );

    expect(
      () => lifecycle.deleteBookmarkById(state, 'bookmark-1'),
      throwsA(isA<DatabaseAccessException>()),
    );
    expect(
      () => lifecycle.deleteAccount(state, 'account-1'),
      throwsA(isA<AccountDeletionException>()),
    );
    expect(state.accounts, hasLength(1));
    expect(state.bookmarks, hasLength(1));
    expect(state.bookmarkOrders, hasLength(1));
  });

  test('deletingAUserGroupMovesBookmarksToAllAndKeepsSourceSnapshot', () {
    final bookmark = BookmarkLifecycleRecord(
      accountName: 'account',
      channelId: 'provider-channel',
      channelJson: 'channel-snapshot',
      categoryJson: '{"categoryId":"provider-news","title":"Provider news"}',
      categoryId: 'group-favorites',
    );
    final state = BookmarkLifecycleState(
      accounts: [],
      bookmarks: [bookmark],
      recentPlaybacks: [],
      bookmarkOrders: const [
        BookmarkOrderRecord(
          channelId: 'provider-channel',
          categoryId: 'group-favorites',
        ),
      ],
      playHistory: [],
      categories: const ['group-favorites'],
      cachedCategories: [],
      cachedChannels: [],
    );

    lifecycle.removeUserGroup(state, 'group-favorites');
    final saved = state.bookmarks.single;
    expect(saved.categoryId, anyOf(isNull, isEmpty));
    expect(saved.channelId, 'provider-channel');
    expect(saved.categoryJson, bookmark.categoryJson);
    expect(state.categories, isEmpty);
    expect(
      state.bookmarkOrders.where((row) => row.categoryId == 'group-favorites'),
      isEmpty,
    );
  });
}

BookmarkLifecycleRecord _bookmark({String accountName = 'before'}) =>
    BookmarkLifecycleRecord(
      accountName: accountName,
      channelId: 'provider-channel',
      channelJson:
          '{"channelId":"provider-channel","cmd":"cmd","logo":"saved-logo"}',
      categoryJson: '{"categoryId":"provider-news","title":"News"}',
      categoryId: 'old-cache-category',
    );
