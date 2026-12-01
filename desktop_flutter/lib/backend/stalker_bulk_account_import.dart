import 'account_media_context.dart';
import 'stalker_account_parser.dart';

class ImportedStalkerAccount {
  const ImportedStalkerAccount({
    required this.accountName,
    required this.url,
    required this.macAddressList,
    this.serialNumber,
    this.deviceId1,
    this.deviceId2,
    this.signature,
  });

  final String accountName;
  final String url;
  final String macAddressList;
  final String? serialNumber;
  final String? deviceId1;
  final String? deviceId2;
  final String? signature;
}

class StalkerBulkAccountImporter {
  const StalkerBulkAccountImporter();

  List<ImportedStalkerAccount> saveBulkAccounts(
    String text, {
    required bool groupAccounts,
    required bool replaceExisting,
    required ImportedStalkerAccount? Function(String accountName) findAccount,
    required void Function(ImportedStalkerAccount account) saveAccount,
  }) {
    final parsed = StalkerPortalParser(
      findAccount: (name) {
        final saved = findAccount(name);
        return saved == null ? null : _toAccount(saved);
      },
      saveAccount: (account) => saveAccount(_fromAccount(account)),
    ).parseAndSave(text, groupAccounts, replaceExisting);
    return parsed.map(_fromAccount).toList(growable: false);
  }

  Account _toAccount(ImportedStalkerAccount imported) {
    final macs = imported.macAddressList
        .split(',')
        .map((mac) => mac.trim())
        .where((mac) => mac.isNotEmpty)
        .toList();
    return Account(
      accountName: imported.accountName,
      dbId: null,
      token: null,
      portalUrl: imported.url,
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: {
        'type': 'STALKER_PORTAL',
        if (macs.isNotEmpty) 'macAddress': macs.first,
        'macAddressList': imported.macAddressList,
        if (imported.serialNumber != null)
          'serialNumber': imported.serialNumber,
        if (imported.deviceId1 != null) 'deviceId1': imported.deviceId1,
        if (imported.deviceId2 != null) 'deviceId2': imported.deviceId2,
        if (imported.signature != null) 'signature': imported.signature,
      },
    );
  }

  ImportedStalkerAccount _fromAccount(Account account) {
    final settings = account.providerSettings;
    final macAddressList =
        settings['macAddressList'] as String? ??
        settings['macAddress'] as String? ??
        '';
    return ImportedStalkerAccount(
      accountName: account.accountName,
      url: account.portalUrl,
      macAddressList: macAddressList,
      serialNumber: settings['serialNumber'] as String?,
      deviceId1: settings['deviceId1'] as String?,
      deviceId2: settings['deviceId2'] as String?,
      signature: settings['signature'] as String?,
    );
  }
}
