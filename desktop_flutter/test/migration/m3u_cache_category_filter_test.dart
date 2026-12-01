import 'package:desktop_flutter/backend/m3u_cache_category_filter.dart';
import 'package:test/test.dart';

void main() {
  const filter = M3uCacheCategoryFilter();
  const all = (rowId: 'all', title: 'All', categoryId: 'all');

  M3uCacheChannel channel(String id, String name) =>
      (channelId: id, name: name, command: 'http://example.test/$id');

  test('createAllCategoryWithAccumulatedChannels_whenNoMatchingCategories', () {
    const categories = [
      (rowId: '1', title: 'News', categoryId: 'news'),
      (rowId: '2', title: 'Sports', categoryId: 'sports'),
    ];
    final buckets = {
      'Misc': List<M3uCacheChannel>.unmodifiable([
        channel('m1', 'Misc One'),
        channel('m2', 'Misc Two'),
      ]),
    };

    final result = filter.filter(categories, buckets);

    expect(result.map((category) => category.title), ['All']);
    expect(buckets, contains('All'));
    expect(buckets['All'], hasLength(2));
  });

  test(
    'singleNonAllCategory_mergesChannelsIntoExistingAll_withImmutableLists',
    () {
      const categories = [
        all,
        (rowId: '1', title: 'Movies', categoryId: 'movies'),
      ];
      final buckets = {
        'All': List<M3uCacheChannel>.unmodifiable([channel('a1', 'All One')]),
        'Movies': List<M3uCacheChannel>.unmodifiable([
          channel('m1', 'Movie One'),
        ]),
      };

      final result = filter.filter(categories, buckets);

      expect(result.map((category) => category.title), ['All']);
      expect(buckets['All'], hasLength(2));
    },
  );

  test('singleNonAllCategory_noChannels_createsAllWhenMissing', () {
    const categories = [(rowId: '1', title: 'Solo', categoryId: 'solo')];
    final buckets = <String, List<M3uCacheChannel>>{};

    final result = filter.filter(categories, buckets);

    expect(result.map((category) => category.title), ['All']);
    expect(buckets, isNot(contains('All')));
  });

  test('categoryFilteringDropsEmptyUncategorizedAndRetainsPopulatedGroups', () {
    const categories = [
      all,
      (rowId: 'news', title: 'News', categoryId: 'news'),
      (rowId: 'uncat', title: 'Uncategorized', categoryId: 'uncat'),
      (rowId: 'empty', title: 'Empty', categoryId: 'empty'),
    ];
    final buckets = {
      'All': [channel('all', 'All')],
      'News': [channel('news', 'News')],
      'Uncategorized': <M3uCacheChannel>[],
    };

    final result = filter.filter(categories, buckets);

    expect(result.map((category) => category.title), ['All', 'News']);
    expect(result.any((category) => category.title == 'Empty'), isFalse);
  });
}
