import 'package:desktop_flutter/backend/account_directory.dart';
import 'package:test/test.dart';

void main() {
  group('AccountServiceGetAllByIdTest', () {
    test(
      'getAllById_keysByPrimaryKey_soBulkOperationsCanAddressAccountsUniquely',
      () {
        final directory = AccountDirectory(
          rows: const [
            AccountDirectoryRow(
              databaseId: 'row-a',
              accountName: 'alpha',
              username: 'user-a',
            ),
            AccountDirectoryRow(
              databaseId: 'row-b',
              accountName: 'beta',
              username: 'user-b',
            ),
            AccountDirectoryRow(
              databaseId: 'row-c',
              accountName: 'gamma',
              username: 'user-c',
            ),
          ],
        );

        final byId = directory.getAllById();

        expect(byId, hasLength(3));
        expect(byId['row-a']!.accountName, 'alpha');
        expect(byId['row-b']!.accountName, 'beta');
        expect(byId['row-c']!.accountName, 'gamma');
      },
    );

    test('getAllById_isKeyedById_notByName_soIdentityIsExplicit', () {
      final directory = AccountDirectory(
        rows: const [
          AccountDirectoryRow(
            databaseId: 'row-a',
            accountName: 'alpha',
            username: 'user-a',
          ),
          AccountDirectoryRow(
            databaseId: 'row-b',
            accountName: 'beta',
            username: 'user-b',
          ),
        ],
      );

      final byId = directory.getAllById();
      final byName = directory.getAll();

      expect(byId, hasLength(2));
      expect(byName, hasLength(2));
      expect(byName['alpha']!.accountName, 'alpha');
      expect(byId['row-b']!.accountName, 'beta');
      expect(byId['row-a']!.accountName, 'alpha');
    });

    test('getAllById_appliesCachedSessionTokens_likeGetAll', () {
      final persisted = const AccountDirectoryRow(
        databaseId: 'row-token',
        accountName: 'token-carrier',
        username: 'user-t',
      );
      final directory = AccountDirectory(rows: [persisted]);

      directory.syncSessionToken('row-token', 'session-token-x');

      expect(persisted.databaseToken, isNull);
      expect(directory.getAllById()['row-token']!.token, 'session-token-x');
    });

    test('getAllById_returnsEmptyMap_whenNoAccountsExist', () {
      expect(AccountDirectory(rows: const []).getAllById(), isEmpty);
    });
  });
}
