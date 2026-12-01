import 'package:desktop_flutter/backend/database_access_exception.dart';
import 'package:desktop_flutter/backend/vod_series_database_contract.dart';
import 'package:test/test.dart';

void main() {
  const database = VodSeriesDatabaseContract();

  group('VodSeriesDbCoverageTest', () {
    test('vodCategoryDb_crudFreshnessAndErrorCoverage', () {
      const accountId = 'vod-account-id';
      database.saveVodCategory(
        accountId,
        const VodSeriesCategoryRecord(
          providerId: 'vod-1',
          accountId: accountId,
          accountAction: 'vod',
          extraJson: '{"x":1}',
        ),
      );
      final categories = database.vodCategories(accountId);
      expect(categories, hasLength(1));
      expect(categories.single.accountId, accountId);
      expect(categories.single.accountAction, 'vod');
      expect(categories.single.extraJson, '{"x":1}');
      expect(database.vodCategoriesAreFresh(accountId, 60000), isTrue);
      database.markVodCategoriesStale(accountId);
      expect(database.vodCategoriesAreFresh(accountId, 1), isFalse);
      database.deleteVodCategories(accountId);
      expect(database.vodCategories(accountId), isEmpty);
      expect(
        () => database.saveVodCategoryWithInsertFailure(),
        throwsA(
          isA<DatabaseAccessException>().having(
            (e) => e.message,
            'message',
            contains('insert'),
          ),
        ),
      );
      expect(
        () => database.deleteVodCategoriesWithFailure(accountId),
        throwsA(
          isA<DatabaseAccessException>().having(
            (e) => e.message,
            'message',
            contains('delete'),
          ),
        ),
      );
      expect(database.vodCategoriesWithFreshnessFailure(accountId), isFalse);
    });

    test('vodChannelDb_crudFreshnessAndErrorCoverage', () {
      const accountId = 'vod-ch-account-id';
      const categoryId = 'vod-cat';
      database.saveVodChannel(
        accountId,
        const VodSeriesChannelRecord(
          providerId: 'ch-1',
          categoryId: categoryId,
          clearKeysJson: '{"k":"v"}',
          extraJson: '{"extra":true}',
        ),
      );
      final channels = database.vodChannels(accountId, categoryId);
      expect(channels, hasLength(1));
      expect(channels.single.categoryId, categoryId);
      expect(channels.single.clearKeysJson, '{"k":"v"}');
      expect(channels.single.extraJson, '{"extra":true}');
      expect(database.vodChannelById('ch-1', categoryId, accountId), isNotNull);
      expect(database.vodChannelByAccount('ch-1', accountId), isNotNull);
      expect(database.vodChannelById('missing', categoryId, accountId), isNull);
      expect(
        database.vodChannelsAreFresh(accountId, categoryId, 60000),
        isTrue,
      );
      database.markVodChannelsStale(accountId, categoryId);
      expect(database.vodChannelsAreFresh(accountId, categoryId, 1), isFalse);
      database.deleteVodChannels(accountId);
      expect(database.vodChannels(accountId, categoryId), isEmpty);
      expect(
        () => database.deleteVodChannelsForCategory(accountId, categoryId),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        () => database.saveVodChannelWithInsertFailure(),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        () => database.deleteVodChannelsWithFailure(accountId),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        database.vodChannelsWithFreshnessFailure(accountId, categoryId),
        isFalse,
      );
    });

    test('seriesCategoryDb_crudFreshnessAndErrors', () {
      const accountId = 'series-account-id';
      database.saveSeriesCategory(
        accountId,
        const VodSeriesCategoryRecord(
          providerId: 's-1',
          accountId: accountId,
          accountAction: 'series',
          extraJson: '{"s":1}',
        ),
      );
      final categories = database.seriesCategories(accountId);
      expect(categories, hasLength(1));
      expect(categories.single.accountId, accountId);
      expect(categories.single.accountAction, 'series');
      expect(categories.single.extraJson, '{"s":1}');
      expect(database.seriesCategoriesAreFresh(accountId, 60000), isTrue);
      database.markSeriesCategoriesStale(accountId);
      expect(database.seriesCategoriesAreFresh(accountId, 1), isFalse);
      database.deleteSeriesCategories(accountId);
      expect(database.seriesCategories(accountId), isEmpty);
      expect(
        () => database.saveSeriesCategoryWithInsertFailure(),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        () => database.deleteSeriesCategoriesWithFailure(accountId),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(database.seriesCategoriesWithFreshnessFailure(accountId), isFalse);
    });

    test('seriesChannelDb_filtersAndErrorCoverage', () {
      const accountId = 'series-ch-account-id';
      const categoryId = 'series-cat';
      database.saveSeriesChannel(
        accountId,
        const VodSeriesChannelRecord(
          providerId: 's-chan-1',
          categoryId: categoryId,
          clearKeysJson: '{"k":"v"}',
          extraJson: '{"extra":false}',
        ),
      );
      final channels = database.seriesChannels(accountId, categoryId);
      expect(channels, hasLength(1));
      expect(channels.single.categoryId, categoryId);
      expect(channels.single.clearKeysJson, '{"k":"v"}');
      expect(channels.single.extraJson, '{"extra":false}');
      expect(
        database.seriesChannelsAreFresh(accountId, categoryId, 60000),
        isTrue,
      );
      database.markSeriesChannelsStale(accountId, categoryId);
      expect(
        database.seriesChannelsAreFresh(accountId, categoryId, 1),
        isFalse,
      );
      expect(database.seriesChannelsByIds(null, ['x']), isEmpty);
      expect(database.seriesChannelsByIds(accountId, [' ', '\t']), isEmpty);
      expect(
        database.seriesChannelsByIds(accountId, [
          's-chan-1',
          's-chan-1',
          '',
          '  ',
        ]),
        hasLength(1),
      );
      expect(
        () => database.deleteSeriesChannelsForCategory(accountId, categoryId),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        () => database.saveSeriesChannelWithInsertFailure(),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        () => database.deleteSeriesChannelsWithFailure(accountId),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(
        database.seriesChannelsWithFreshnessFailure(accountId, categoryId),
        isFalse,
      );
    });
  });
}
