class AccountCategoryRow {
  const AccountCategoryRow({
    required this.accountId,
    required this.action,
    required this.databaseId,
    required this.providerId,
    required this.title,
  });

  final String accountId;
  final String action;
  final String databaseId;
  final String providerId;
  final String title;
}

/// Resolves a category key against local and provider identities in one account.
class AccountScopedCategoryLookup {
  const AccountScopedCategoryLookup();

  AccountCategoryRow? resolve({
    required List<AccountCategoryRow> rows,
    required String? accountId,
    required String action,
    required String? categoryKey,
  }) {
    final account = accountId?.trim() ?? '';
    final key = categoryKey?.trim() ?? '';
    if (account.isEmpty || key.isEmpty) return null;
    final scoped = rows.where(
      (row) => row.accountId == account && row.action == action,
    );
    for (final row in scoped) {
      if (row.databaseId == key) return row;
    }
    final normalizedKey = key.toLowerCase();
    for (final row in scoped) {
      if (row.title.trim().toLowerCase() == normalizedKey) return row;
    }
    for (final row in scoped) {
      if (row.providerId == key) return row;
    }
    return null;
  }
}
