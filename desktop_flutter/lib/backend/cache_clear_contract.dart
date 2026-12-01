import 'database_access_exception.dart';

const cacheTableNames = <String>[
  'Category',
  'Channel',
  'VodCategory',
  'VodChannel',
  'SeriesCategory',
  'SeriesChannel',
];

/// Mutable database fixture for exercising cache-clear row transitions.
/// It models table rows and account endpoint values but does not open SQLite.
class CacheClearDatabaseFixture {
  CacheClearDatabaseFixture({
    required Map<String, Map<String, int>> rowsByAccount,
    required Map<String, String?> portalUrls,
    Set<String> missingTables = const {},
    this.orphanedLiveChannels = 0,
    this.freelistCount = 0,
  }) : rowsByAccount = {
         for (final entry in rowsByAccount.entries)
           entry.key: Map.of(entry.value),
       },
       portalUrls = Map.of(portalUrls),
       missingTables = Set.of(missingTables);

  final Map<String, Map<String, int>> rowsByAccount;
  final Map<String, String?> portalUrls;
  final Set<String> missingTables;
  int orphanedLiveChannels;

  /// Supplied by the test fixture as the equivalent PRAGMA result.
  final int freelistCount;
}

class CacheClearContract {
  CacheClearContract();

  CacheClearDatabaseFixture? _lastDatabase;

  void clearAccount(CacheClearDatabaseFixture database, String accountId) {
    _lastDatabase = database;
    _requireTables(database, cacheTableNames);
    final rows = database.rowsByAccount.putIfAbsent(accountId, () => {});
    for (final table in cacheTableNames) {
      rows[table] = 0;
    }
    database.portalUrls[accountId] = null;
    database.orphanedLiveChannels = 0;
  }

  void clearAll(CacheClearDatabaseFixture database) {
    _lastDatabase = database;
    _requireTables(database, cacheTableNames);
    for (final rows in database.rowsByAccount.values) {
      for (final table in cacheTableNames) {
        rows[table] = 0;
      }
    }
    for (final accountId in database.portalUrls.keys.toList()) {
      database.portalUrls[accountId] = null;
    }
    database.orphanedLiveChannels = 0;
  }

  int rowsForAccount(CacheClearDatabaseFixture database, String table, String accountId) =>
      database.rowsByAccount[accountId]?[table] ?? 0;

  int tableRows(CacheClearDatabaseFixture database, String table) =>
      database.rowsByAccount.values.fold<int>(
        0,
        (total, rows) => total + (rows[table] ?? 0),
      );

  String? portalUrl(CacheClearDatabaseFixture database, String accountId) =>
      database.portalUrls[accountId];

  int get freelistCount => _lastDatabase?.freelistCount ?? 0;

  int get orphanedLiveChannelCount =>
      _lastDatabase?.orphanedLiveChannels ?? 0;

  void saveLiveCategoryAndChannel({
    required CacheClearDatabaseFixture database,
    required String accountId,
    required String categoryId,
    required String channelId,
  }) {
    if (categoryId.trim().isEmpty || channelId.trim().isEmpty) return;
    final rows = database.rowsByAccount.putIfAbsent(accountId, () => {});
    rows['Category'] = (rows['Category'] ?? 0) + 1;
    rows['Channel'] = (rows['Channel'] ?? 0) + 1;
    database.orphanedLiveChannels = 0;
  }

  bool tableExists(CacheClearDatabaseFixture database, String table) =>
      !database.missingTables.contains(table);

  void clearAccountTransactionally(
    CacheClearDatabaseFixture database,
    String accountId,
  ) {
    _lastDatabase = database;
    _requireTables(database, [...cacheTableNames, 'SeriesEpisode']);
    clearAccount(database, accountId);
  }

  void _requireTables(CacheClearDatabaseFixture database, Iterable<String> tables) {
    for (final table in tables) {
      if (!tableExists(database, table)) {
        throw DatabaseAccessException('Required cache table is missing: $table');
      }
    }
  }
}
