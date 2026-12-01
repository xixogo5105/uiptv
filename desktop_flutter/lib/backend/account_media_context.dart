enum AccountAction { itv, vod, series }

class Account {
  Account({
    required this.accountName,
    required this.dbId,
    required this.token,
    required this.portalUrl,
    required this.action,
    required this.cacheEnabled,
    required this.providerSettings,
  });

  String accountName;
  String? dbId;
  String? token;
  String portalUrl;
  AccountAction action;
  bool cacheEnabled;
  final Map<String, Object?> providerSettings;

  bool get isNotConnected {
    if (providerSettings['type'] != 'STALKER_PORTAL') return false;
    return token == null || token!.trim().isEmpty;
  }
}

class AccountView {
  AccountView._({
    required this.accountName,
    required this.dbId,
    required this.token,
    required this.portalUrl,
    required this.cacheEnabled,
    required this.providerSettings,
  });

  factory AccountView.from(Account account) => AccountView._(
    accountName: account.accountName,
    dbId: account.dbId,
    token: account.token,
    portalUrl: account.portalUrl,
    cacheEnabled: account.cacheEnabled,
    providerSettings: Map<String, Object?>.unmodifiable(
      account.providerSettings,
    ),
  );

  final String accountName;
  final String? dbId;
  final String? token;
  final String portalUrl;
  final bool cacheEnabled;
  final Map<String, Object?> providerSettings;

  Account toAccount(AccountAction action) => Account(
    accountName: accountName,
    dbId: dbId,
    token: token,
    portalUrl: portalUrl,
    action: action,
    cacheEnabled: cacheEnabled,
    providerSettings: Map<String, Object?>.of(providerSettings),
  );
}

class AccountMediaContext {
  const AccountMediaContext(this.account, this.action);

  final AccountView account;
  final AccountAction action;

  static AccountMediaContext? from(Account? account, {AccountAction? action}) {
    if (account == null) return null;
    return AccountMediaContext(
      AccountView.from(account),
      action ?? account.action,
    );
  }

  Account toAccount() => account.toAccount(action);

  AccountMediaContext withAction(AccountAction action) =>
      AccountMediaContext(account, action);
}

abstract class AccountCopy {
  static Account? detached(Account? source) {
    if (source == null) return null;
    return Account(
      accountName: source.accountName,
      dbId: source.dbId,
      token: source.token,
      portalUrl: source.portalUrl,
      action: source.action,
      cacheEnabled: source.cacheEnabled,
      providerSettings: Map<String, Object?>.from(source.providerSettings),
    );
  }

  static Account forReloadPhase(Account source, AccountAction action) {
    final copy = detached(source)!;
    copy.action = action;
    return copy;
  }

  static Account forMac(Account source, String macAddress) {
    final settings = Map<String, Object?>.from(source.providerSettings);
    final existing = (settings['macAddressList'] as String?) ??
        (settings['macAddress'] as String?) ??
        '';
    final macs = existing
        .split(',')
        .map((value) => value.replaceAll(' ', '').trim())
        .where((value) => value.isNotEmpty)
        .toList();
    if (!macs.contains(macAddress)) macs.add(macAddress);
    settings['macAddress'] = macAddress;
    settings['macAddressList'] = macs.join(',');
    return Account(
      accountName: source.accountName,
      dbId: null,
      token: null,
      portalUrl: source.portalUrl,
      action: source.action,
      cacheEnabled: source.cacheEnabled,
      providerSettings: settings,
    );
  }
}
