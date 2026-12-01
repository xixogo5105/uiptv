import 'xtreme_credentials.dart';

class PersistedAccountCredentials {
  const PersistedAccountCredentials({
    required this.accountName,
    required this.accountType,
    required this.username,
    required this.password,
    this.xtremeCredentialsJson,
    this.macAddress,
    this.macAddressList,
  });

  final String accountName;
  final String accountType;
  final String username;
  final String password;
  final String? xtremeCredentialsJson;
  final String? macAddress;
  final String? macAddressList;
}

class AccountPersistenceGuards {
  const AccountPersistenceGuards();

  PersistedAccountCredentials beforeSave(PersistedAccountCredentials account) {
    if (account.accountType == 'STALKER_PORTAL') {
      final orderedMacs = <String>[];
      final primary = account.macAddress?.replaceAll(' ', '') ?? '';
      if (primary.trim().isNotEmpty) orderedMacs.add(primary);
      final list = account.macAddressList ?? '';
      for (final rawMac in list.split(',')) {
        final mac = rawMac.replaceAll(' ', '');
        if (mac.trim().isNotEmpty && !orderedMacs.contains(mac)) {
          orderedMacs.add(mac);
        }
      }
      if (orderedMacs.isEmpty) return account;
      final normalizedPrimary =
          primary.trim().isNotEmpty && orderedMacs.contains(primary)
          ? primary
          : orderedMacs.first;
      return PersistedAccountCredentials(
        accountName: account.accountName,
        accountType: account.accountType,
        username: account.username,
        password: account.password,
        xtremeCredentialsJson: account.xtremeCredentialsJson,
        macAddress: normalizedPrimary,
        macAddressList: orderedMacs.join(','),
      );
    }
    if (account.accountType != 'XTREME_API') return account;

    final credentials = const XtremeCredentials();
    var entries = credentials.parse(account.xtremeCredentialsJson ?? '');
    if (entries.isEmpty &&
        account.username.trim().isNotEmpty &&
        account.password.trim().isNotEmpty) {
      entries = [
        (
          username: account.username,
          password: account.password,
          isDefault: true,
        ),
      ];
    }
    if (entries.isEmpty) return account;
    final normalized = credentials.normalize(
      entries,
      defaultUsername: account.username,
    );
    final selected = credentials.resolveDefault(normalized);
    return PersistedAccountCredentials(
      accountName: account.accountName,
      accountType: account.accountType,
      username: selected?.username ?? account.username,
      password: selected?.password ?? account.password,
      xtremeCredentialsJson: credentials.toJson(normalized),
      macAddress: account.macAddress,
      macAddressList: account.macAddressList,
    );
  }
}
