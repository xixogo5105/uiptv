import 'package:desktop_flutter/backend/database_access_exception.dart';
import 'package:desktop_flutter/backend/sqlite_table_sync_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SQLiteTableSyncCoverageTest', () {
    test('replacementConstraintFailureRollsBackDeletion', () {
      const sync = SqliteTableSyncContract();
      const source = SqliteAccountDatabaseFixture(
        accounts: [SqliteAccountRow(id: 1, accountName: 'source', value: null)],
      );
      const target = SqliteAccountDatabaseFixture(
        accounts: [SqliteAccountRow(id: 2, accountName: 'target', value: 'preserved')],
        accountValueNotNull: true,
      );

      expect(
        () => sync.replaceAccountRows(source: source, target: target),
        throwsA(isA<DatabaseAccessException>()),
      );
      expect(target.accounts, [const SqliteAccountRow(id: 2, accountName: 'target', value: 'preserved')]);
    });

    test('schemaMetadataNamesAreQuotedWhenCopyingAndReplacing', () {
      const sync = SqliteTableSyncContract();
      final result = sync.copyTableWithQuotedColumns(
        columns: ['id', 'select', 'space name', 'quote"name'],
        row: {'id': '1', 'select': 'reserved', 'space name': 'space', 'quote"name': 'quote'},
      );
      expect(result.rowsCopied, 1);
      expect(result.rowValues['select'], 'reserved');
      expect(result.rowValues['space name'], 'space');
      expect(result.rowValues['quote"name'], 'quote');
    });

    test('syncAndReplaceTablesCopyRowsAndHandleEmptyTables', () {
      const sync = SqliteTableSyncContract();
      const source = SqliteAccountDatabaseFixture(accounts: [
        SqliteAccountRow(id: 1, accountName: 'source-one'),
        SqliteAccountRow(id: 2, accountName: 'source-two'),
      ]);
      const target = SqliteAccountDatabaseFixture(accounts: [
        SqliteAccountRow(id: 1, accountName: 'old-one'),
        SqliteAccountRow(id: 3, accountName: 'old-three'),
      ]);

      expect(sync.syncAccountRows(source, target), 2);
      expect(target.accounts, hasLength(3));
      expect(target.accounts.first.accountName, 'source-one');

      expect(sync.replaceAccountTable(source, target), 2);
      expect(target.accounts, hasLength(2));
      expect(target.accounts.any((row) => row.accountName == 'old-three'), isFalse);

      const empty = SqliteAccountDatabaseFixture(accounts: []);
      expect(sync.replaceAccountTable(empty, target), 0);
      expect(target.accounts, isEmpty);
    });

    test('publishedSelectionsRemapAccountsAndSkipUnknownRows', () {
      const sync = SqliteTableSyncContract();
      const fixture = PublishedM3uSyncFixture(
        sourceAccountNames: {'1': 'provider', '2': 'missing'},
        targetAccountIdsByName: {'provider': '7', 'other': '8'},
        sourceSelections: [
          PublishedSelectionRow(accountId: '1'),
          PublishedSelectionRow(accountId: '2'),
          PublishedSelectionRow(accountId: '__bookmarks__'),
        ],
        targetSelections: [PublishedSelectionRow(accountId: '8')],
        sourceCategorySelections: [
          PublishedCategorySelectionRow(accountId: '1', categoryName: 'News', selected: '1'),
          PublishedCategorySelectionRow(accountId: '2', categoryName: 'Ignored', selected: '0'),
        ],
        sourceChannelSelections: [
          PublishedChannelSelectionRow(accountId: '__bookmarks__', categoryName: 'Sports', channelId: 'channel-1', selected: '1'),
          PublishedChannelSelectionRow(accountId: '1', categoryName: 'News', channelId: 'channel-2', selected: '0'),
        ],
      );

      expect(sync.syncPublishedSelections(fixture), 2);
      expect(sync.syncPublishedCategorySelections(fixture), 1);
      expect(sync.firstPublishedCategoryAccountId(fixture), '7');
      expect(sync.syncPublishedChannelSelections(fixture), 2);
    });

    test('configurationSyncReturnsFalseWhenTheSourceHasNoConfigurationRow', () {
      const sync = SqliteTableSyncContract();
      expect(sync.syncConfiguration(sourceHasConfigurationRow: false), isFalse);
    });
  });
}
