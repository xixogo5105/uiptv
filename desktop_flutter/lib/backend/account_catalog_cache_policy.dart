import 'account_media_context.dart';

/// Default-on account cache preference with explicit per-account overrides.
class AccountCacheSettings {
  final Map<String, bool> _enabledByAccount = {};

  bool isEnabled(String? accountId) {
    final id = accountId?.trim() ?? '';
    if (id.isEmpty) return true;
    return _enabledByAccount[id] ?? true;
  }

  void save(String? accountId, bool enabled) {
    final id = accountId?.trim() ?? '';
    if (id.isEmpty) return;
    _enabledByAccount[id] = enabled;
  }
}

class AccountCacheReloadPolicy {
  const AccountCacheReloadPolicy();

  List<String> skippedReloadMessages(Account account) => account.cacheEnabled
      ? const []
      : const ['Caching is disabled for this account. Skipping.'];
}

typedef AccountReloadProgressCallback =
    void Function(String message, AccountAction phase);

class AccountReloadProgressReporter {
  const AccountReloadProgressReporter(this.onProgress);

  final AccountReloadProgressCallback onProgress;

  void report(String message, AccountAction phase) => onProgress(message, phase);
}

/// In-memory lifecycle adapter for clearing every catalogue table on disable.
/// A persistent database adapter can replace this state holder without
/// changing the cache preference and asynchronous clear contract.
class AccountCatalogCacheLifecycle {
  AccountCatalogCacheLifecycle({
    required this.settings,
    Map<String, Set<String>> initialTables = const {},
  }) : _tablesByAccount = {
         for (final entry in initialTables.entries)
           entry.key: Set.of(entry.value),
       };

  static const catalogTables = [
    'Category',
    'Channel',
    'VodCategory',
    'VodChannel',
    'SeriesCategory',
    'SeriesChannel',
    'SeriesEpisode',
  ];

  final AccountCacheSettings settings;
  final Map<String, Set<String>> _tablesByAccount;

  bool allTablesPopulated(String accountId) =>
      (_tablesByAccount[accountId]?.length ?? 0) == catalogTables.length;

  bool allTablesEmpty(String accountId) =>
      (_tablesByAccount[accountId]?.isEmpty ?? true);

  Future<void> setCacheEnabled(Account account, bool enabled) async {
    account.cacheEnabled = enabled;
    settings.save(account.dbId, enabled);
    if (!enabled) {
      await Future<void>.delayed(Duration.zero);
      _tablesByAccount.remove(account.dbId);
    }
  }
}
