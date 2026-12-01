import 'package:desktop_flutter/backend/xtreme_cache_reloader_helpers_contract.dart';
import 'package:test/test.dart';

void main() {
  group('XtremeApiCacheReloaderCoverageTest', () {
    test('credentialAndActionHelpersHandleGroupedAndStandaloneAccounts', () {
      const helpers = XtremeCacheReloaderHelpersContract();
      const account = XtremeCacheCredential(username: 'original', password: 'secret');
      expect(
        helpers.credentialAccounts(account: account),
        [account],
      );

      final grouped = helpers.credentialAccounts(
        account: account,
        groupedCredentialsJson:
            '[{"username":"one","password":"one-pass"},'
            '{"username":"two","password":"two-pass"}]',
      );
      expect(grouped.map((credential) => credential.username), ['one', 'two']);
      expect(grouped.first.password, 'one-pass');
      expect(grouped.first.token, isNull);
      expect(helpers.isVodOrSeriesAction('vod'), isTrue);
      expect(helpers.isVodOrSeriesAction('series'), isTrue);
      expect(helpers.isVodOrSeriesAction('itv'), isFalse);
    });

    test('globalLookupAndGroupingHelpersHandleAssignedAndOrphanedChannels', () {
      const helpers = XtremeCacheReloaderHelpersContract();
      const assigned = XtremeCacheHelperChannel(channelId: 'assigned', categoryId: '1');
      const orphan = XtremeCacheHelperChannel(channelId: 'orphan', categoryId: 'missing');
      const noCategory = XtremeCacheHelperChannel(channelId: 'none', categoryId: '');
      expect(helpers.hasUsableGlobalLookupChannels([]), isFalse);
      expect(helpers.hasUsableGlobalLookupChannels([orphan]), isTrue);
      expect(helpers.hasCategoryAssignments([assigned]), isTrue);
      expect(helpers.hasCategoryAssignments([noCategory]), isFalse);

      const category = XtremeCacheHelperCategory(categoryId: '1', title: 'News');
      final grouping = helpers.groupChannelsByKnownCategory(
        [assigned, orphan], [category],
      );
      expect(grouping.matchedByCategory['1'], [assigned]);
      expect(grouping.orphaned, [orphan]);

      final withUncategorized = helpers.categoriesWithUncategorizedIfNeeded(
        [category], [orphan],
      );
      expect(withUncategorized, hasLength(2));
      expect(helpers.isUncategorizedCategory(withUncategorized.last), isTrue);
      final saved = {'1': category, 'uncategorized': withUncategorized.last};
      expect(helpers.findUncategorizedCategory(saved), withUncategorized.last);
    });

    test('emptyFetchResultsRespectCensoringAndReturnHandledState', () {
      const helpers = XtremeCacheReloaderHelpersContract();
      const empty = XtremeCategoryFetchResult(
        channelsByCategory: {}, rawCount: 0, filteredCount: 0,
      );
      expect(
        helpers.handleEmptyCategoryFetchResult(result: empty, censoringEnabled: false).handled,
        isTrue,
      );
      const removedByCensoring = XtremeCategoryFetchResult(
        channelsByCategory: {}, rawCount: 0, filteredCount: 2,
      );
      expect(
        helpers.handleEmptyCategoryFetchResult(
          result: removedByCensoring, censoringEnabled: true,
        ).handled,
        isTrue,
      );
      const nonEmpty = XtremeCategoryFetchResult(
        channelsByCategory: {}, rawCount: 1, filteredCount: 1,
      );
      expect(
        helpers.handleEmptyCategoryFetchResult(result: nonEmpty, censoringEnabled: false).handled,
        isFalse,
      );
    });
  });
}
