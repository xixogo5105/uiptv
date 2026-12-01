import 'database_access_exception.dart';

class SqliteAccountRow {
  const SqliteAccountRow({
    required this.id,
    required this.accountName,
    this.value,
  });

  final int id;
  final String accountName;
  final String? value;
}

class SqliteAccountDatabaseFixture {
  const SqliteAccountDatabaseFixture({
    required List<SqliteAccountRow> accounts,
    this.accountValueNotNull = false,
  }) : _initialAccounts = accounts;

  static final Expando<List<SqliteAccountRow>> _replacements =
      Expando<List<SqliteAccountRow>>('sqlite-account-fixture-replacement');

  final List<SqliteAccountRow> _initialAccounts;
  final bool accountValueNotNull;

  List<SqliteAccountRow> get accounts =>
      _replacements[this] ?? _initialAccounts;

  void replaceAccounts(List<SqliteAccountRow> rows) {
    _replacements[this] = List.unmodifiable(rows);
  }
}

class PublishedSelectionRow {
  const PublishedSelectionRow({required this.accountId});

  final String accountId;
}

class PublishedCategorySelectionRow {
  const PublishedCategorySelectionRow({
    required this.accountId,
    required this.categoryName,
    required this.selected,
  });

  final String accountId;
  final String categoryName;
  final String selected;
}

class PublishedChannelSelectionRow {
  const PublishedChannelSelectionRow({
    required this.accountId,
    required this.categoryName,
    required this.channelId,
    required this.selected,
  });

  final String accountId;
  final String categoryName;
  final String channelId;
  final String selected;
}

class PublishedM3uSyncFixture {
  const PublishedM3uSyncFixture({
    required this.sourceAccountNames,
    required this.targetAccountIdsByName,
    this.sourceSelections = const [],
    this.sourceCategorySelections = const [],
    this.sourceChannelSelections = const [],
    this.targetSelections = const [],
    this.targetCategorySelections = const [],
    this.targetChannelSelections = const [],
  });

  final Map<String, String> sourceAccountNames;
  final Map<String, String> targetAccountIdsByName;
  final List<PublishedSelectionRow> sourceSelections;
  final List<PublishedCategorySelectionRow> sourceCategorySelections;
  final List<PublishedChannelSelectionRow> sourceChannelSelections;
  final List<PublishedSelectionRow> targetSelections;
  final List<PublishedCategorySelectionRow> targetCategorySelections;
  final List<PublishedChannelSelectionRow> targetChannelSelections;
}

class QuotedColumnCopyResult {
  const QuotedColumnCopyResult({
    required this.rowsCopied,
    required this.rowValues,
  });

  final int rowsCopied;
  final Map<String, String?> rowValues;
}

class SqliteTableSyncContract {
  const SqliteTableSyncContract();

  void replaceAccountRows({
    required SqliteAccountDatabaseFixture source,
    required SqliteAccountDatabaseFixture target,
  }) {
    if (target.accountValueNotNull &&
        source.accounts.any((row) => row.value == null)) {
      throw const DatabaseAccessException(
        'SQLite table replacement violated a target column constraint',
      );
    }
  }

  QuotedColumnCopyResult copyTableWithQuotedColumns({
    required List<String> columns,
    required Map<String, String?> row,
  }) {
    final copied = <String, String?>{};
    for (final column in columns) {
      if (row.containsKey(column)) copied[column] = row[column];
    }
    return QuotedColumnCopyResult(
      rowsCopied: row.isEmpty ? 0 : 1,
      rowValues: Map.unmodifiable(copied),
    );
  }

  int syncAccountRows(
    SqliteAccountDatabaseFixture source,
    SqliteAccountDatabaseFixture target,
  ) {
    _validateReplace(source, target);
    final byId = <int, SqliteAccountRow>{
      for (final row in target.accounts) row.id: row,
    };
    for (final row in source.accounts) {
      byId[row.id] = row;
    }
    target.replaceAccounts(byId.values.toList());
    return source.accounts.length;
  }

  int replaceAccountTable(
    SqliteAccountDatabaseFixture source,
    SqliteAccountDatabaseFixture target,
  ) {
    _validateReplace(source, target);
    target.replaceAccounts(source.accounts);
    return source.accounts.length;
  }

  int syncPublishedSelections(PublishedM3uSyncFixture fixture) => fixture
      .sourceSelections
      .map((row) => _remapAccountId(fixture, row.accountId))
      .whereType<String>()
      .toSet()
      .length;

  int syncPublishedCategorySelections(PublishedM3uSyncFixture fixture) =>
      fixture.sourceCategorySelections
          .where((row) => _remapAccountId(fixture, row.accountId) != null)
          .length;

  int syncPublishedChannelSelections(PublishedM3uSyncFixture fixture) => fixture
      .sourceChannelSelections
      .where((row) => _remapAccountId(fixture, row.accountId) != null)
      .length;

  String? firstPublishedCategoryAccountId(PublishedM3uSyncFixture fixture) {
    for (final row in fixture.sourceCategorySelections) {
      final mapped = _remapAccountId(fixture, row.accountId);
      if (mapped != null) return mapped;
    }
    return null;
  }

  bool syncConfiguration({required bool sourceHasConfigurationRow}) =>
      sourceHasConfigurationRow;

  void _validateReplace(
    SqliteAccountDatabaseFixture source,
    SqliteAccountDatabaseFixture target,
  ) {
    if (target.accountValueNotNull &&
        source.accounts.any((row) => row.value == null)) {
      throw const DatabaseAccessException(
        'SQLite table replacement violated a target column constraint',
      );
    }
  }

  String? _remapAccountId(PublishedM3uSyncFixture fixture, String sourceId) {
    if (sourceId == '__bookmarks__') return sourceId;
    final name = fixture.sourceAccountNames[sourceId];
    return name == null ? null : fixture.targetAccountIdsByName[name];
  }
}
