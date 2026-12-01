import 'account_persistence_guards.dart';
import 'bookmark_crud_contract.dart';

class PopupBackendFlowCoverageContract {
  const PopupBackendFlowCoverageContract();

  Map<String, Object?> saveAccountMacs() {
    final saved = _saveStalkerAccount(
      accountName: 'mac-flow-account',
      macAddress: 'AA:BB:CC:DD:EE:FF',
      macAddressList:
          'aa:bb:cc:dd:ee:ff, 11:22:33:44:55:66,11:22:33:44:55:66',
    );
    return _accountMacResult(saved, 'mac-flow-account');
  }

  Map<String, Object?> updateAccountMacs() {
    final savedAccounts = <String, PersistedAccountCredentials>{};
    savedAccounts['mac-update-account'] = _saveStalkerAccount(
      accountName: 'mac-update-account',
      macAddress: 'AA:AA:AA:AA:AA:AA',
      macAddressList: 'AA:AA:AA:AA:AA:AA,BB:BB:BB:BB:BB:BB',
    );
    savedAccounts['mac-update-account'] = _saveStalkerAccount(
      accountName: 'mac-update-account',
      macAddress: 'CC:CC:CC:CC:CC:CC',
      macAddressList: 'CC:CC:CC:CC:CC:CC,DD:DD:DD:DD:DD:DD',
    );
    return _accountMacResult(
      savedAccounts['mac-update-account'],
      'mac-update-account',
    );
  }

  Map<String, Object?> removeBookmarkCategoryById() {
    final bookmarks = BookmarkCrudServiceContract()
      ..addCategory(const BookmarkCrudCategory(id: '', name: 'Sports'))
      ..addCategory(const BookmarkCrudCategory(id: '', name: 'Sports'));
    final before = bookmarks.categories
        .where((category) => category.name == 'Sports')
        .length;
    final toRemove = bookmarks.categories.firstWhere(
      (category) => category.name == 'Sports',
    );
    bookmarks.removeCategory(toRemove);
    final remaining = bookmarks.categories
        .where((category) => category.name == 'Sports')
        .toList();
    return {
      'duplicateNamedCategoriesBefore': before,
      'duplicateNamedCategoriesAfter': remaining.length,
      'removedIdStillPresent': remaining.any(
        (category) => category.id == toRemove.id,
      ),
    };
  }

  PersistedAccountCredentials _saveStalkerAccount({
    required String accountName,
    required String macAddress,
    required String macAddressList,
  }) => const AccountPersistenceGuards().beforeSave(
    PersistedAccountCredentials(
      accountName: accountName,
      accountType: 'STALKER_PORTAL',
      username: 'user',
      password: 'pass',
      macAddress: macAddress,
      macAddressList: macAddressList,
    ),
  );

  Map<String, Object?> _accountMacResult(
    PersistedAccountCredentials? saved,
    String accountName,
  ) => {
    'accountFound': saved?.accountName == accountName,
    'defaultMac': saved?.macAddress,
    'normalizedMacList': _normalizedMacList(saved?.macAddressList),
  };

  List<String> _normalizedMacList(String? csv) => (csv ?? '')
      .split(',')
      .map((mac) => mac.trim().toLowerCase())
      .where((mac) => mac.isNotEmpty)
      .toSet()
      .toList()
    ..sort();
}
