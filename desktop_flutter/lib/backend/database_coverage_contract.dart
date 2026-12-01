import 'database_access_exception.dart';
import 'sqlite_database.dart';

class BackendConfigurationFixture {
  const BackendConfigurationFixture({this.serverPort = '8888'});
  final String serverPort;
}

class DatabaseCoverageAccount {
  const DatabaseCoverageAccount({
    required this.id,
    required this.name,
    required this.username,
    required this.type,
    required this.httpMethod,
    required this.timezone,
    required this.pinToTop,
    this.serverPortalUrl,
  });

  final String id;
  final String name;
  final String username;
  final String type;
  final String httpMethod;
  final String timezone;
  final bool pinToTop;
  final String? serverPortalUrl;
}

class DatabaseCoverageCategory {
  const DatabaseCoverageCategory({
    required this.id,
    required this.databaseId,
    required this.accountId,
    required this.title,
  });

  final String id;
  final String databaseId;
  final String accountId;
  final String title;
}

class DatabaseCoverageChannel {
  const DatabaseCoverageChannel({
    required this.id,
    required this.name,
    required this.manifestType,
    this.drmLicenseUrl,
  });

  final String id;
  final String name;
  final String manifestType;
  final String? drmLicenseUrl;
}

class BackendDatabaseCoverageContract {
  BackendDatabaseCoverageContract()
    : _database = SqliteDatabase.open(':memory:') {
    _database.executeScript('''
      PRAGMA foreign_keys = ON;
      CREATE TABLE Configuration (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        serverPort TEXT NOT NULL DEFAULT '8888'
      );
      INSERT INTO Configuration(id, serverPort) VALUES (1, '8888');
      CREATE TABLE Account (
        id TEXT PRIMARY KEY,
        accountName TEXT NOT NULL UNIQUE,
        username TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT '',
        httpMethod TEXT NOT NULL DEFAULT '',
        timezone TEXT NOT NULL DEFAULT '',
        pinToTop INTEGER NOT NULL DEFAULT 0,
        serverPortalUrl TEXT
      );
      CREATE TABLE Category (
        databaseId TEXT PRIMARY KEY,
        categoryId TEXT NOT NULL,
        accountId TEXT NOT NULL REFERENCES Account(id) ON DELETE CASCADE,
        title TEXT NOT NULL
      );
      CREATE INDEX category_account_idx ON Category(accountId);
      CREATE TABLE Channel (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        channelId TEXT NOT NULL,
        categoryId TEXT NOT NULL REFERENCES Category(databaseId) ON DELETE CASCADE,
        name TEXT NOT NULL,
        manifestType TEXT NOT NULL DEFAULT '',
        drmLicenseUrl TEXT
      );
      CREATE INDEX channel_category_idx ON Channel(categoryId);
      CREATE TABLE SeriesWatchState (id INTEGER PRIMARY KEY);
      CREATE TABLE VodWatchState (id INTEGER PRIMARY KEY);
      CREATE TABLE SeriesWatchingNowSnapshot (id INTEGER PRIMARY KEY);
    ''');
  }

  final SqliteDatabase _database;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _database.close();
    _closed = true;
  }

  void saveConfiguration(BackendConfigurationFixture configuration) {
    _database.execute('UPDATE Configuration SET serverPort = ? WHERE id = 1', [
      configuration.serverPort,
    ]);
  }

  BackendConfigurationFixture readConfiguration() =>
      BackendConfigurationFixture(
        serverPort:
            _database
                    .query('SELECT serverPort FROM Configuration WHERE id = 1')
                    .single['serverPort']
                as String,
      );

  String get databasePath => ':memory:';
  bool get serverRunning => false;
  void stopServer() {}

  void clearWatchingNowState() {
    _database.executeScript('''
      DELETE FROM SeriesWatchingNowSnapshot;
      DELETE FROM SeriesWatchState;
      DELETE FROM VodWatchState;
    ''');
  }

  int get seriesWatchStateCount =>
      (_database
                  .query('SELECT COUNT(*) AS count FROM SeriesWatchState')
                  .single['count']
              as num)
          .toInt();

  int get sqliteFreelistCount => _database.freelistCount;

  void saveAccount(DatabaseCoverageAccount account) {
    _database.execute(
      '''
      INSERT INTO Account
        (id, accountName, username, type, httpMethod, timezone, pinToTop, serverPortalUrl)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        accountName = excluded.accountName,
        username = excluded.username,
        type = excluded.type,
        httpMethod = excluded.httpMethod,
        timezone = excluded.timezone,
        pinToTop = excluded.pinToTop,
        serverPortalUrl = excluded.serverPortalUrl
      ''',
      [
        account.id,
        account.name,
        account.username,
        account.type,
        account.httpMethod,
        account.timezone,
        account.pinToTop,
        account.serverPortalUrl,
      ],
    );
  }

  void insertAccountDefaultsFixture() {
    _database.execute(
      '''
      INSERT INTO Account(id, accountName, username, type, httpMethod, timezone)
      VALUES (?, ?, ?, ?, ?, ?)
      ''',
      ['defaults-id', 'acc-defaults', 'user', '', '', ''],
    );
  }

  DatabaseCoverageAccount? accountByName(String name) => _accountFrom(
    _database.query('SELECT * FROM Account WHERE accountName = ?', [name]),
  );

  DatabaseCoverageAccount? accountById(String id) =>
      _accountFrom(_database.query('SELECT * FROM Account WHERE id = ?', [id]));

  List<DatabaseCoverageAccount> get accounts => [
    for (final row in _database.query('SELECT * FROM Account ORDER BY rowid'))
      _account(row),
  ];

  void saveServerPortalUrl(DatabaseCoverageAccount account) {
    if (account.id.isEmpty) return;
    _database.execute('UPDATE Account SET serverPortalUrl = ? WHERE id = ?', [
      account.serverPortalUrl,
      account.id,
    ]);
  }

  void saveCategories(
    String accountId,
    List<DatabaseCoverageCategory> categories,
  ) {
    _database.transaction(() {
      _database.execute('DELETE FROM Category WHERE accountId = ?', [
        accountId,
      ]);
      for (final category in categories) {
        _database.execute(
          '''
          INSERT INTO Category(databaseId, categoryId, accountId, title)
          VALUES (?, ?, ?, ?)
          ''',
          [category.databaseId, category.id, accountId, category.title],
        );
      }
    });
  }

  List<DatabaseCoverageCategory> categoriesForAccount(String accountId) => [
    for (final row in _database.query(
      'SELECT * FROM Category WHERE accountId = ? ORDER BY rowid',
      [accountId],
    ))
      _category(row),
  ];

  DatabaseCoverageCategory? categoryByDatabaseId(
    String databaseId,
    String accountId,
  ) => _categoryFrom(
    _database.query(
      'SELECT * FROM Category WHERE databaseId = ? AND accountId = ?',
      [databaseId, accountId],
    ),
  );

  void deleteCategoriesForAccount(String accountId) {
    _database.execute('DELETE FROM Category WHERE accountId = ?', [accountId]);
  }

  void deleteCategoriesForAccountWithFailure(String accountId) {
    try {
      _database.execute(
        'DELETE FROM MissingCategoryTable WHERE accountId = ?',
        [accountId],
      );
    } on SqliteDatabaseException catch (error) {
      throw DatabaseAccessException(
        'Unable to execute delete all query',
        error,
      );
    }
  }

  void insertChannel(
    String categoryDatabaseId,
    DatabaseCoverageChannel channel,
  ) {
    _insertChannel(categoryDatabaseId, channel);
  }

  void saveChannels(
    String categoryDatabaseId,
    String accountId,
    List<DatabaseCoverageChannel> channels,
  ) {
    final category = _database.query(
      'SELECT databaseId FROM Category WHERE databaseId = ? AND accountId = ?',
      [categoryDatabaseId, accountId],
    );
    if (category.isEmpty) return;
    final identities = <String>{};
    _database.transaction(() {
      _database.execute('DELETE FROM Channel WHERE categoryId = ?', [
        categoryDatabaseId,
      ]);
      for (final channel in channels) {
        final id = channel.id.trim();
        final name = channel.name.trim();
        final identity = id.isNotEmpty
            ? 'id:${id.toLowerCase()}'
            : 'name:${name.toLowerCase()}';
        if (identities.add(identity)) {
          _insertChannel(
            categoryDatabaseId,
            DatabaseCoverageChannel(
              id: channel.id,
              name: name,
              manifestType: channel.manifestType,
              drmLicenseUrl: channel.drmLicenseUrl,
            ),
          );
        }
      }
    });
  }

  int channelCountForAccount(String accountId) =>
      (_database
                  .query(
                    '''
                    SELECT COUNT(*) AS count
                    FROM Channel c JOIN Category cat ON cat.databaseId = c.categoryId
                    WHERE cat.accountId = ?
                    ''',
                    [accountId],
                  )
                  .single['count']
              as num)
          .toInt();

  List<DatabaseCoverageChannel> channelsForCategory(
    String categoryDatabaseId,
  ) => [
    for (final row in _database.query(
      'SELECT * FROM Channel WHERE categoryId = ? ORDER BY id',
      [categoryDatabaseId],
    ))
      _channel(row),
  ];

  DatabaseCoverageChannel? channelByIdAndAccount(
    String channelId,
    String accountId,
  ) => _channelFrom(
    _database.query(
      '''
      SELECT c.* FROM Channel c
      JOIN Category cat ON cat.databaseId = c.categoryId
      WHERE c.channelId = ? AND cat.accountId = ?
      ORDER BY c.id LIMIT 1
      ''',
      [channelId, accountId],
    ),
  );

  void deleteChannelsForAccount(String accountId) {
    _database.execute(
      '''
      DELETE FROM Channel
      WHERE categoryId IN (SELECT databaseId FROM Category WHERE accountId = ?)
      ''',
      [accountId],
    );
  }

  DatabaseCoverageAccount? _accountFrom(List<Map<String, Object?>> rows) =>
      rows.isEmpty ? null : _account(rows.first);

  DatabaseCoverageAccount _account(Map<String, Object?> row) =>
      DatabaseCoverageAccount(
        id: row['id'] as String,
        name: row['accountName'] as String,
        username: row['username'] as String,
        type: (row['type'] as String).isEmpty
            ? 'stalker_portal'
            : row['type'] as String,
        httpMethod: (row['httpMethod'] as String).isEmpty
            ? 'GET'
            : row['httpMethod'] as String,
        timezone: (row['timezone'] as String).isEmpty
            ? 'Europe/London'
            : row['timezone'] as String,
        pinToTop: (row['pinToTop'] as num) != 0,
        serverPortalUrl: row['serverPortalUrl'] as String?,
      );

  DatabaseCoverageCategory? _categoryFrom(List<Map<String, Object?>> rows) =>
      rows.isEmpty ? null : _category(rows.first);

  DatabaseCoverageCategory _category(Map<String, Object?> row) =>
      DatabaseCoverageCategory(
        id: row['categoryId'] as String,
        databaseId: row['databaseId'] as String,
        accountId: row['accountId'] as String,
        title: row['title'] as String,
      );

  void _insertChannel(
    String categoryDatabaseId,
    DatabaseCoverageChannel channel,
  ) {
    _database.execute(
      '''
      INSERT INTO Channel(channelId, categoryId, name, manifestType, drmLicenseUrl)
      VALUES (?, ?, ?, ?, ?)
      ''',
      [
        channel.id,
        categoryDatabaseId,
        channel.name,
        channel.manifestType,
        channel.drmLicenseUrl,
      ],
    );
  }

  DatabaseCoverageChannel? _channelFrom(List<Map<String, Object?>> rows) =>
      rows.isEmpty ? null : _channel(rows.first);

  DatabaseCoverageChannel _channel(Map<String, Object?> row) =>
      DatabaseCoverageChannel(
        id: row['channelId'] as String,
        name: row['name'] as String,
        manifestType: row['manifestType'] as String,
        drmLicenseUrl: row['drmLicenseUrl'] as String?,
      );
}
