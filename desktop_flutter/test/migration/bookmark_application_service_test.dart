import 'dart:convert';

import 'package:desktop_flutter/backend/bookmark_application_contract.dart';
import 'package:test/test.dart';

void main() {
  group('BookmarkApplicationServiceTest', () {
    test('cachedVodAndSeriesBookmarksKeepTheirOwnProviderCategorySnapshot', () {
      final service = BookmarkApplicationServiceContract(BookmarkApplicationFixture());
      for (final mode in [BookmarkCatalogMode.vod, BookmarkCatalogMode.series]) {
        final saved = service.saveBookmark(BookmarkSaveRequest(
          accountId: 'bookmark-cached-${mode.name}', categoryDbId: 'local-category',
          providerCategoryId: 'provider-${mode.name}', mode: mode, providerItemId: 'item', title: 'Title', command: 'http://stream/item',
        ));
        final record = service.getBookmark(saved!.bookmarkId)!;
        expect(record.categoryJson, contains('provider-${mode.name}'));
      }
    });

    test('saveBookmarkDetectsDuplicatesAndListPagination', () {
      final service = BookmarkApplicationServiceContract(BookmarkApplicationFixture());
      const request = BookmarkSaveRequest(
        accountId: 'bookmark-save-id', categoryDbId: 'local-cat', providerCategoryId: 'cat-api',
        mode: BookmarkCatalogMode.itv, providerItemId: 'ch-1', title: 'Channel One', command: 'http://stream/1',
        logo: 'logo', drmType: 'widevine', drmLicense: 'http://license',
        clearKeysJson: '{}', inputstreamAddon: 'inputstream', manifestType: 'hls',
      );
      final saved = service.saveBookmark(request)!;
      final duplicate = service.saveBookmark(request)!;
      expect(saved.action, 'saved');
      expect(duplicate.action, 'exists');
      expect(service.listBookmarks(0, 10), hasLength(1));
      expect(service.listBookmarks(0, 10).first.logo, 'logo');
      final bookmark = service.getBookmark(saved.bookmarkId)!;
      expect(bookmark.categoryId == null || bookmark.categoryId!.isEmpty, isTrue);
      expect(jsonDecode(bookmark.categoryJson)['categoryId'], 'cat-api');
      expect(service.listBookmarks(99, 10), isEmpty);
      expect(service.listBookmarks(-5, 0), hasLength(1));
      expect(service.saveBookmark(null), isNull);
      expect(service.saveBookmark(const BookmarkSaveRequest(
        accountId: 'bookmark-save-id', categoryDbId: 'local-cat', mode: BookmarkCatalogMode.itv,
        providerItemId: '', title: '', command: '',
      )), isNull);
    });

    test('buildPlaylistGroupsUncategorizedAndNamedCategories', () {
      final service = BookmarkApplicationServiceContract(const BookmarkApplicationFixture(
        bookmarks: [
          BookmarkApplicationRecord(
            id: 'bookmark-1', accountName: 'bookmark-playlist', channelId: 'ch-1',
            channelName: 'Uncategorized', command: 'cmd', categoryTitle: '',
          ),
          BookmarkApplicationRecord(
            id: 'bookmark-2', accountName: 'bookmark-playlist', channelId: 'ch-2',
            channelName: 'Categorized', command: 'cmd', categoryId: 'favorites',
            categoryTitle: 'Favorites',
          ),
        ],
        categories: [BookmarkApplicationCategory(id: 'favorites', name: 'Favorites')],
      ));
      final playlist = service.buildPlaylist('127.0.0.1:8888');
      expect(playlist, startsWith('#EXTM3U'));
      expect(playlist, contains('group-title="Misc"'));
      expect(playlist, contains('group-title="Favorites"'));
      expect(playlist, contains('/bookmarkEntry.ts?bookmarkId='));
      expect(service.listCategories(), hasLength(1));
      expect(service.getBookmark('bookmark-1'), isNotNull);

      service.saveBookmarkOrders({'bookmark-1': 3});
      service.deleteBookmark('bookmark-1');
    });

    test('saveBookmarkUsesTheSelectedFavoritesCategory', () {
      final service = BookmarkApplicationServiceContract(const BookmarkApplicationFixture(
        categories: [BookmarkApplicationCategory(id: 'sports-category', name: 'Sports')],
      ));
      final saved = service.saveBookmark(const BookmarkSaveRequest(
        accountId: 'bookmark-category-save-id', categoryDbId: '', mode: BookmarkCatalogMode.itv,
        providerItemId: 'ch-category', title: 'Sports Channel', command: 'http://stream/category',
        favoritesCategoryId: 'sports-category',
      ));
      expect(saved!.action, 'saved');
      expect(service.getBookmark(saved.bookmarkId)!.categoryId, 'sports-category');
      expect(service.saveBookmark(const BookmarkSaveRequest(
        accountId: 'bookmark-category-save-id', categoryDbId: '', mode: BookmarkCatalogMode.itv,
        providerItemId: 'ch-invalid-category', title: 'Invalid Destination', command: 'cmd',
        favoritesCategoryId: 'missing-category',
      )), isNull);
    });

    test('recentBookmarkCanBeMovedIntoCategoryAndRemovedWithoutDeletingFavourite', () {
      final service = BookmarkApplicationServiceContract(const BookmarkApplicationFixture(
        categories: [BookmarkApplicationCategory(id: 'sports-category', name: 'Sports')],
        recentBookmarks: [BookmarkApplicationRecord(
          id: 'recent:recent-channel', accountName: 'bookmark-recent-move',
          channelId: 'recent-channel', channelName: 'Recent station',
          command: 'http://stream/recent', isRecent: true,
        )],
      ));
      var recentId = service.listRecentBookmarks().first.id;
      expect(recentId, startsWith('recent:'));
      expect(service.moveBookmarkToCategory(recentId, 'sports-category'), isTrue);
      final promoted = service.listRecentBookmarks().first;
      expect(promoted.id, isNot(startsWith('recent:')));
      expect(promoted.categoryId, 'sports-category');
      expect(service.listBookmarks(0, 10), hasLength(1));
      expect(service.removeRecentBookmark(promoted.id), isTrue);
      expect(service.listRecentBookmarks(), isEmpty);
      expect(service.listBookmarks(0, 10), hasLength(1));
      expect(service.moveBookmarkToCategory(promoted.id, ''), isTrue);
      expect(service.getBookmark(promoted.id)!.categoryId, '');
      expect(service.removeRecentBookmark('missing-recent'), isFalse);
    });

    test('channelBookmarkIdsAreScopedByAccountAndCatalogueMode', () {
      final service = BookmarkApplicationServiceContract(const BookmarkApplicationFixture(
        bookmarkIdsByAccountMode: {
          'bookmark-channel-state-id:itv': {'provider-channel': 'bookmark-1'},
          'bookmark-channel-state-id:vod': {},
        },
      ));
      final ids = service.listBookmarkIdsForChannels('bookmark-channel-state-id', BookmarkCatalogMode.itv);
      expect(ids, hasLength(1));
      expect(ids['provider-channel'], 'bookmark-1');
      expect(service.listBookmarkIdsForChannels(
        'bookmark-channel-state-id', BookmarkCatalogMode.vod,
      ).containsKey('provider-channel'), isFalse);
    });

    test('saveBookmarkResolvesLiveCategoryAndChannelSnapshotWhenCatalogTablesAreEmpty', () {
      final service = BookmarkApplicationServiceContract(const BookmarkApplicationFixture(
        categoryRowsByAccountMode: {'bookmark-live-catalog-id:vod': 0},
      ));
      final saved = service.saveBookmark(
        const BookmarkSaveRequest(
          accountId: 'bookmark-live-catalog-id', categoryDbId: 'vod-cat',
          mode: BookmarkCatalogMode.vod, providerItemId: 'movie-42',
          title: 'Current Movie', command: 'cmd://movie-42',
          logo: 'https://img.example/movie.jpg', cacheEnabled: false,
        ),
        liveProviderCategories: const [BookmarkProviderCategory(providerId: 'vod-cat', title: 'Movies')],
      );
      expect(saved!.action, 'saved');
      expect(service.categoryRowCount('bookmark-live-catalog-id', BookmarkCatalogMode.vod), 0);
      final bookmark = service.getBookmark(saved.bookmarkId)!;
      expect(bookmark.categoryTitle, 'Movies');
      expect(bookmark.categoryJson, contains('vod-cat'));
      expect(bookmark.channelJson, contains('movie-42'));
      expect(service.listBookmarks(0, 10).first.logo, 'https://img.example/movie.jpg');
    });
  });
}
