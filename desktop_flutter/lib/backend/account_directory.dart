class AccountDirectoryRow {
  const AccountDirectoryRow({
    required this.databaseId,
    required this.accountName,
    required this.username,
    this.databaseToken,
    this.serverPortalUrl,
    this.action,
    this.pinToTop = false,
  });

  final String databaseId;
  final String accountName;
  final String username;
  final String? databaseToken;
  final String? serverPortalUrl;
  final String? action;
  final bool pinToTop;
}

class AccountDirectoryView {
  const AccountDirectoryView({
    required this.databaseId,
    required this.accountName,
    required this.username,
    required this.token,
    this.serverPortalUrl,
    this.action,
    this.pinToTop = false,
  });

  final String databaseId;
  final String accountName;
  final String username;
  final String? token;
  final String? serverPortalUrl;
  final String? action;
  final bool pinToTop;

  bool get isNotConnected => token == null || token!.trim().isEmpty;
}

class AccountDirectory {
  AccountDirectory({
    required List<AccountDirectoryRow> rows,
    Map<String, String> sessionTokens = const {},
  }) : rows = List<AccountDirectoryRow>.of(rows),
       sessionTokens = Map<String, String>.of(sessionTokens);

  final List<AccountDirectoryRow> rows;
  final Map<String, String> sessionTokens;

  Map<String, AccountDirectoryView> getAllById() {
    final result = <String, AccountDirectoryView>{};
    for (final row in rows) {
      final id = row.databaseId.trim();
      if (id.isNotEmpty) result[id] = _view(row);
    }
    return result;
  }

  Map<String, AccountDirectoryView> getAll() {
    final result = <String, AccountDirectoryView>{};
    for (final row in rows) {
      result[row.accountName] = _view(row);
    }
    return result;
  }

  AccountDirectoryView? getById(String databaseId) {
    for (final row in rows) {
      if (row.databaseId == databaseId) return _view(row);
    }
    return null;
  }

  AccountDirectoryView? getByName(String accountName) {
    for (final row in rows) {
      if (row.accountName == accountName) return _view(row);
    }
    return null;
  }

  void save(AccountDirectoryRow row) {
    final existingIndex = rows.indexWhere(
      (saved) =>
          (row.databaseId.trim().isNotEmpty &&
              saved.databaseId == row.databaseId) ||
          (row.databaseId.trim().isEmpty &&
              saved.accountName == row.accountName),
    );
    if (existingIndex < 0) {
      rows.add(row);
      return;
    }

    final previous = rows[existingIndex];
    final persisted = AccountDirectoryRow(
      databaseId: row.databaseId.trim().isNotEmpty
          ? row.databaseId
          : previous.databaseId,
      accountName: row.accountName,
      username: row.username,
      databaseToken: row.databaseToken,
      serverPortalUrl: row.serverPortalUrl ?? previous.serverPortalUrl,
      action: row.action,
      pinToTop: row.pinToTop,
    );
    final sessionConfigurationChanged =
        previous.accountName != persisted.accountName ||
        previous.username != persisted.username ||
        (row.serverPortalUrl != null &&
            previous.serverPortalUrl != persisted.serverPortalUrl);
    if (sessionConfigurationChanged) {
      sessionTokens.remove(_sessionKey(previous.databaseId, previous.accountName));
      sessionTokens.remove(_sessionKey(persisted.databaseId, persisted.accountName));
    }
    rows[existingIndex] = persisted;
  }

  void deleteAll() {
    sessionTokens.clear();
    rows.clear();
  }

  void syncSessionToken(String databaseId, String? token) {
    final row = rows.cast<AccountDirectoryRow?>().firstWhere(
      (candidate) => candidate?.databaseId == databaseId,
      orElse: () => null,
    );
    final key = _sessionKey(databaseId, row?.accountName);
    if (key.isEmpty) return;
    if (token != null && token.trim().isNotEmpty) {
      sessionTokens[key] = token;
    } else {
      sessionTokens.remove(key);
    }
  }

  AccountDirectoryView _view(AccountDirectoryRow row) {
    final cached = sessionTokens[_sessionKey(row.databaseId, row.accountName)];
    final persistedToken = row.databaseToken;
    final token = persistedToken != null && persistedToken.trim().isNotEmpty
        ? persistedToken
        : cached;
    return AccountDirectoryView(
      databaseId: row.databaseId,
      accountName: row.accountName,
      username: row.username,
      token: token,
      serverPortalUrl: row.serverPortalUrl,
      action: row.action,
      pinToTop: row.pinToTop,
    );
  }

  String _sessionKey(String databaseId, String? accountName) {
    final id = databaseId.trim();
    if (id.isNotEmpty) return id;
    return accountName?.trim().toLowerCase() ?? '';
  }
}
