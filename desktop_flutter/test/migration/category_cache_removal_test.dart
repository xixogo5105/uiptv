import 'package:desktop_flutter/backend/category_cache_removal.dart';
import 'package:test/test.dart';

void main() {
  group('CategoryCacheRemovalService', () {
    test('getInstance_returnsCachedServiceInstance', () {
      expect(
        CategoryCacheRemovalService.getInstance(),
        same(CategoryCacheRemovalService.getInstance()),
      );
    });

    test('removeCachedCategories_removesLiveCategoriesAndChannelsOnly', () {
      final state = CategoryCacheRemovalState(
        categories: const [
          CachedCategory(
            dbId: 'cat-news-row',
            providerId: 'live-news',
            accountId: 'account-1',
            kind: 'live',
          ),
          CachedCategory(
            dbId: 'cat-sports-row',
            providerId: 'live-sports',
            accountId: 'account-1',
            kind: 'live',
          ),
          CachedCategory(
            dbId: 'other-account-row',
            providerId: 'live-news',
            accountId: 'account-2',
            kind: 'live',
          ),
        ],
        channels: const [
          CachedItem(
            id: 'news-1',
            accountId: 'account-1',
            categoryId: 'cat-news-row',
            kind: 'live',
          ),
          CachedItem(
            id: 'news-2',
            accountId: 'account-1',
            categoryId: 'cat-news-row',
            kind: 'live',
          ),
          CachedItem(
            id: 'sports-1',
            accountId: 'account-1',
            categoryId: 'cat-sports-row',
            kind: 'live',
          ),
        ],
        episodes: const [],
        bookmarks: const [
          CachedItem(
            id: 'news-1',
            accountId: 'account-1',
            categoryId: 'live-news',
            kind: 'live',
          ),
        ],
        watchStates: const [],
        watchingNowSnapshots: const [],
        freelistPages: 3,
      );

      final result = CategoryCacheRemovalService.getInstance()
          .removeCachedCategories(
            state: state,
            accountId: 'account-1',
            accountAction: 'itv',
            categoryDbIds: ['cat-news-row', 'all', 'cat-news-row'],
          );

      expect(result.requestedCategoryCount, 1);
      expect(result.removedCategoryCount, 1);
      expect(result.removedItemCount, 2);
      expect(state.categories.map((row) => row.dbId), [
        'cat-sports-row',
        'other-account-row',
      ]);
      expect(state.channels.map((row) => row.id), ['sports-1']);
      expect(state.bookmarks, hasLength(1));
      expect(state.freelistPages, 0);
    });

    test('removeCachedCategories_removesVodCacheButKeepsWatchingNowState', () {
      final state = CategoryCacheRemovalState(
        categories: const [
          CachedCategory(
            dbId: 'vod-action-row',
            providerId: 'vod-action',
            accountId: 'account-1',
            kind: 'vod',
          ),
          CachedCategory(
            dbId: 'vod-drama-row',
            providerId: 'vod-drama',
            accountId: 'account-1',
            kind: 'vod',
          ),
        ],
        channels: const [
          CachedItem(
            id: 'movie-1',
            accountId: 'account-1',
            categoryId: 'vod-action',
            kind: 'vod',
          ),
          CachedItem(
            id: 'movie-2',
            accountId: 'account-1',
            categoryId: 'vod-action',
            kind: 'vod',
          ),
          CachedItem(
            id: 'movie-3',
            accountId: 'account-1',
            categoryId: 'vod-drama',
            kind: 'vod',
          ),
        ],
        episodes: const [],
        bookmarks: const [],
        watchStates: const [
          CachedItem(
            id: 'movie-1',
            accountId: 'account-1',
            categoryId: 'vod-action',
            kind: 'vod-watch',
          ),
        ],
        watchingNowSnapshots: const [],
      );

      final result = CategoryCacheRemovalService.getInstance()
          .removeCachedCategories(
            state: state,
            accountId: 'account-1',
            accountAction: 'vod',
            categoryDbIds: ['vod-action-row'],
          );

      expect(result.requestedCategoryCount, 1);
      expect(result.removedCategoryCount, 1);
      expect(result.removedItemCount, 2);
      expect(state.categories.map((row) => row.providerId), ['vod-drama']);
      expect(state.channels.map((row) => row.id), ['movie-3']);
      expect(state.watchStates, hasLength(1));
      expect(state.watchStates.single.categoryId, 'vod-action');
    });

    test('removeCachedCategories_removesSeriesCacheAndEpisodesButKeepsWatchingNowState', () {
      final state = CategoryCacheRemovalState(
        categories: const [
          CachedCategory(
            dbId: 'series-comedy-row',
            providerId: 'series-comedy',
            accountId: 'account-1',
            kind: 'series',
          ),
          CachedCategory(
            dbId: 'series-crime-row',
            providerId: 'series-crime',
            accountId: 'account-1',
            kind: 'series',
          ),
        ],
        channels: const [
          CachedItem(
            id: 'series-1',
            accountId: 'account-1',
            categoryId: 'series-comedy',
            kind: 'series',
          ),
          CachedItem(
            id: 'series-2',
            accountId: 'account-1',
            categoryId: 'series-crime',
            kind: 'series',
          ),
        ],
        episodes: const [
          CachedItem(
            id: 'episode-1',
            accountId: 'account-1',
            categoryId: 'series-comedy',
            kind: 'episode',
            parentId: 'series-1',
          ),
          CachedItem(
            id: 'episode-2',
            accountId: 'account-1',
            categoryId: 'series-comedy',
            kind: 'episode',
            parentId: 'series-1',
          ),
          CachedItem(
            id: 'episode-3',
            accountId: 'account-1',
            categoryId: 'series-crime',
            kind: 'episode',
            parentId: 'series-2',
          ),
        ],
        bookmarks: const [],
        watchStates: const [
          CachedItem(
            id: 'series-1',
            accountId: 'account-1',
            categoryId: 'series-comedy',
            kind: 'series-watch',
          ),
        ],
        watchingNowSnapshots: const [
          CachedItem(
            id: 'series-1',
            accountId: 'account-1',
            categoryId: 'series-comedy',
            kind: 'series-snapshot',
          ),
        ],
      );

      final result = CategoryCacheRemovalService.getInstance()
          .removeCachedCategories(
            state: state,
            accountId: 'account-1',
            accountAction: 'series',
            categoryDbIds: ['series-comedy-row'],
          );

      expect(result.requestedCategoryCount, 1);
      expect(result.removedCategoryCount, 1);
      expect(result.removedItemCount, 3);
      expect(state.categories.map((row) => row.providerId), ['series-crime']);
      expect(state.channels.map((row) => row.id), ['series-2']);
      expect(state.episodes.map((row) => row.id), ['episode-3']);
      expect(state.watchStates.single.categoryId, 'series-comedy');
      expect(state.watchingNowSnapshots.single.categoryId, 'series-comedy');
    });
  });
}
