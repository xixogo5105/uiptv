import 'dart:convert';

import 'account_scoped_category_lookup.dart';

/// Account and action scoped category snapshots with the Java cache semantics.
///
/// This fixture-friendly state holder is storage agnostic; it does not provide
/// SQLite durability or replace the database repository.
class AccountCategoryCache {
  final Map<String, _CategorySnapshot> _snapshots = {};

  List<AccountCategoryRow> getCached({
    required String? accountId,
    required String action,
  }) {
    final key = _key(accountId, action);
    if (key == null) return const [];
    return List.unmodifiable(_snapshots[key]?.rows ?? const []);
  }

  void saveAll({
    required String accountId,
    required String action,
    required List<AccountCategoryRow> rows,
    required DateTime savedAt,
  }) {
    final normalizedAccount = accountId.trim();
    if (normalizedAccount.isEmpty) return;
    _snapshots[_composeKey(normalizedAccount, action)] = _CategorySnapshot(
      rows: List.unmodifiable(
        rows
            .where(
              (row) =>
                  row.accountId == normalizedAccount && row.action == action,
            )
            .toList(),
      ),
      savedAt: savedAt,
    );
  }

  List<AccountCategoryRow> getFreshOrFetch({
    required String accountId,
    required String action,
    required DateTime now,
    required Duration ttl,
    required List<AccountCategoryRow> Function() fetch,
  }) {
    final cached = getCached(accountId: accountId, action: action);
    final key = _key(accountId, action)!;
    final savedAt = _snapshots[key]?.savedAt;
    if (cached.isNotEmpty &&
        savedAt != null &&
        now.difference(savedAt) <= ttl) {
      return cached;
    }

    final fetched = fetch();
    if (fetched.isEmpty) return cached;
    saveAll(accountId: accountId, action: action, rows: fetched, savedAt: now);
    return getCached(accountId: accountId, action: action);
  }

  String readToJson({required String? accountId, required String action}) =>
      jsonEncode(
        getCached(accountId: accountId, action: action)
            .map(
              (row) => {
                'accountId': row.accountId,
                'action': row.action,
                'dbId': row.databaseId,
                'categoryId': row.providerId,
                'title': row.title,
              },
            )
            .toList(growable: false),
      );

  String? _key(String? accountId, String action) {
    final account = accountId?.trim() ?? '';
    if (account.isEmpty) return null;
    return _composeKey(account, action);
  }

  String _composeKey(String accountId, String action) => '$accountId|$action';
}

class _CategorySnapshot {
  const _CategorySnapshot({required this.rows, required this.savedAt});

  final List<AccountCategoryRow> rows;
  final DateTime savedAt;
}
