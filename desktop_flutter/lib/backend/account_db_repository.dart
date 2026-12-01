class PersistedAccountRow {
  const PersistedAccountRow({
    required this.databaseId,
    required this.accountName,
    required this.username,
    required this.password,
    required this.url,
    required this.macAddress,
    this.serverPortalUrl,
  });

  final String databaseId;
  final String accountName;
  final String username;
  final String password;
  final String url;
  final String macAddress;
  final String? serverPortalUrl;

  PersistedAccountRow copyWith({
    String? databaseId,
    String? accountName,
    String? username,
    String? password,
    String? url,
    String? macAddress,
    String? serverPortalUrl,
  }) => PersistedAccountRow(
    databaseId: databaseId ?? this.databaseId,
    accountName: accountName ?? this.accountName,
    username: username ?? this.username,
    password: password ?? this.password,
    url: url ?? this.url,
    macAddress: macAddress ?? this.macAddress,
    serverPortalUrl: serverPortalUrl ?? this.serverPortalUrl,
  );
}

class AccountDbRepository {
  const AccountDbRepository();

  static final Map<String, PersistedAccountRow> _rows = {};

  void save(PersistedAccountRow account) => _rows[account.databaseId] = account;

  PersistedAccountRow? getByName(String accountName) {
    for (final account in _rows.values) {
      if (account.accountName == accountName) return account;
    }
    return null;
  }

  PersistedAccountRow? getById(String databaseId) => _rows[databaseId];

  void saveServerPortalUrl(PersistedAccountRow? account) {
    if (account == null || account.databaseId.trim().isEmpty) return;
    final persisted = _rows[account.databaseId];
    if (persisted == null) return;
    _rows[account.databaseId] = persisted.copyWith(
      serverPortalUrl: account.serverPortalUrl ?? '',
    );
  }
}
