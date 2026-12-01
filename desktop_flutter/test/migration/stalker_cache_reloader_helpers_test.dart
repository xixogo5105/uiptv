import 'package:desktop_flutter/backend/stalker_cache_reloader_helpers_contract.dart';
import 'package:test/test.dart';

void main() {
  group('StalkerPortalCacheReloaderCoverageTest', () {
    test('derivesNamedGenresAndCountsUnnamedProviderIds', () {
      const helpers = StalkerCacheReloaderHelpersContract();
      const news = StalkerCacheHelperChannel(
        id: 'news', categoryId: 'news', extraJson: '{"category_name":" News "}',
      );
      const sports = StalkerCacheHelperChannel(
        id: 'sports', categoryId: 'sports', extraJson: '{"genre":"Sports"}',
      );
      const unnamed = StalkerCacheHelperChannel(
        id: 'unknown', categoryId: 'unknown', extraJson: '{"category":"null"}',
      );
      final derived = helpers.deriveCategoriesFromChannels([news, sports, unnamed, null]);

      expect(derived.map((category) => category.categoryId), ['news', 'sports']);
      expect(derived.map((category) => category.title), ['News', 'Sports']);
      expect(helpers.countUnnamedGenreIds([news, sports, unnamed], derived), 1);
      expect(helpers.deriveCategoriesFromChannels([]), isEmpty);
      expect(
        helpers.resolveGenreTitle(const StalkerCacheHelperChannel(
          id: 'empty', categoryId: '', extraJson: 'not-json',
        )),
        isNull,
      );
      expect(helpers.resolveGenreTitle(sports), 'Sports');
      expect(helpers.genreTitleFromChannelJson(null, 'category'), isNull);
    });

    test('groupsChannelsAndAddsUncategorizedCategoryOnlyForOrphans', () {
      const helpers = StalkerCacheReloaderHelpersContract();
      const news = StalkerCacheHelperCategory(categoryId: '1', title: 'News');
      const uncategorized = StalkerCacheHelperCategory(
        categoryId: 'uncategorized', title: 'Uncategorized',
      );
      const matched = StalkerCacheHelperChannel(
        id: '1-channel', categoryId: '1', extraJson: '{}',
      );
      const orphan = StalkerCacheHelperChannel(
        id: 'missing-channel', categoryId: 'missing', extraJson: '{}',
      );
      final grouping = helpers.groupChannelsByCategory([matched, orphan], [news]);
      expect(grouping.matchedChannelsByCategoryId['1'], [matched]);
      expect(grouping.orphanedChannels, [orphan]);

      final withSynthetic = helpers.categoriesWithUncategorizedIfNeeded([news], [orphan]);
      expect(withSynthetic, hasLength(2));
      expect(withSynthetic.any((category) => category.title == 'Uncategorized'), isTrue);
      final alreadyPresent = helpers.categoriesWithUncategorizedIfNeeded(
        [news, uncategorized], [orphan],
      );
      expect(alreadyPresent, hasLength(2));
      expect(helpers.isUncategorizedCategory(uncategorized), isTrue);
      expect(helpers.isUncategorizedCategory(news), isFalse);
      expect(
        helpers.findUncategorizedCategory({'1': news, 'uncategorized': uncategorized}),
        uncategorized,
      );
      expect(helpers.findUncategorizedCategory({'1': news}), isNull);
    });

    test('categoryPaginationStopsSafelyOnAllPortalResponses', () {
      const helpers = StalkerCacheReloaderHelpersContract();
      const one = StalkerCacheHelperChannel(
        id: 'one', categoryId: 'one', extraJson: '{}',
      );
      expect(helpers.categoryPageResult(
        page: 0, total: 1, pageRows: [one], accumulated: {'one': one},
        categoryCount: 0,
      ).complete, isTrue);
      expect(helpers.categoryPageResult(
        page: 0, total: -1, pageRows: const [], accumulated: {'one': one},
        categoryCount: 1,
      ).complete, isFalse);
      expect(helpers.categoryPageResult(
        page: 1, total: 1, pageRows: const [], accumulated: {'one': one},
        categoryCount: 1,
      ).complete, isTrue);
      expect(
        () => helpers.categoryPageResult(
          page: 1, total: 3, pageRows: const [], accumulated: {'one': one},
          categoryCount: 1,
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => helpers.categoryPageResult(
          page: 2, total: -1, pageRows: [one], accumulated: {'one': one},
          categoryCount: 1,
        ),
        throwsA(isA<StateError>()),
      );
      expect(helpers.categoryPageResult(
        page: 1, total: -1,
        pageRows: const [StalkerCacheHelperChannel(
          id: 'two', categoryId: 'two', extraJson: '{}',
        )],
        accumulated: {'one': one}, categoryCount: 1,
      ).complete, isFalse);
    });

    test('catalogueAndGenreParsingHandleEmptyMalformedAndValidInputs', () {
      const helpers = StalkerCacheReloaderHelpersContract();
      expect(helpers.parseCatalogueJson(' ').channels, isNull);
      expect(helpers.parseCatalogueJson('not-json').channels, isEmpty);
      expect(helpers.countUnnamedGenreIds(null, const []), 0);
      expect(helpers.countUnnamedGenreIds(const [], const []), 0);
      expect(helpers.resolveGenreTitle(null), isNull);
    });
  });
}
