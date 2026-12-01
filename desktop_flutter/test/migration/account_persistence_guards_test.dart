import 'package:desktop_flutter/backend/account_persistence_guards.dart';
import 'package:desktop_flutter/backend/xtreme_credentials.dart';
import 'package:test/test.dart';

void main() {
  group('AccountServiceCredentialsGuardTest', () {
    test('xtremeSeedsSingleCredentialWhenMissingJson', () {
      const account = PersistedAccountCredentials(
        accountName: 'xtreme-guard-1',
        accountType: 'XTREME_API',
        username: 'user1',
        password: 'pass1',
      );
      final service = _AccountStore();

      service.save(account);

      final reloaded = service.getByName('xtreme-guard-1')!;
      final entries = const XtremeCredentials().parse(
        reloaded.xtremeCredentialsJson!,
      );
      expect(entries, hasLength(1));
      final selected = const XtremeCredentials().resolveDefault(entries);
      expect(selected, isNotNull);
      expect(selected!.username, 'user1');
      expect(selected.password, 'pass1');
    });

    test('xtremeNormalizesDefaultToUsernameWhenJsonProvided', () {
      const account = PersistedAccountCredentials(
        accountName: 'xtreme-guard-2',
        accountType: 'XTREME_API',
        username: 'beta',
        password: 'passB',
        xtremeCredentialsJson:
            '[{"username":"alpha","password":"passA","default":false},'
            '{"username":"beta","password":"passB","default":false}]',
      );
      final service = _AccountStore();

      service.save(account);

      final reloaded = service.getByName('xtreme-guard-2')!;
      final entries = const XtremeCredentials().parse(
        reloaded.xtremeCredentialsJson!,
      );
      final selected = const XtremeCredentials().resolveDefault(entries);
      expect(selected, isNotNull);
      expect(selected!.username, 'beta');
      expect(selected.password, 'passB');
    });

    test('stalkerMacGuardKeepsSingleEntryAndDefault', () {
      const account = PersistedAccountCredentials(
        accountName: 'stalker-guard-1',
        accountType: 'STALKER_PORTAL',
        username: 'user',
        password: 'pass',
        macAddress: '00:11:22:33:44:55',
      );
      final service = _AccountStore();

      service.save(account);

      final reloaded = service.getByName('stalker-guard-1')!;
      expect(reloaded.macAddress, '00:11:22:33:44:55');
      expect(reloaded.macAddressList, '00:11:22:33:44:55');
    });

    test('stalkerMacGuardSetsDefaultWhenMissing', () {
      const account = PersistedAccountCredentials(
        accountName: 'stalker-guard-2',
        accountType: 'STALKER_PORTAL',
        username: 'user',
        password: 'pass',
        macAddressList: '00:11:22:33:44:56,00:11:22:33:44:57',
      );
      final service = _AccountStore();

      service.save(account);

      final reloaded = service.getByName('stalker-guard-2')!;
      expect(reloaded.macAddress, isNotNull);
      expect(reloaded.macAddress, isNotEmpty);
      expect(reloaded.macAddressList, isNotEmpty);
    });
  });
}

class _AccountStore {
  final _guards = const AccountPersistenceGuards();
  final Map<String, PersistedAccountCredentials> _rows = {};

  void save(PersistedAccountCredentials account) {
    _rows[account.accountName] = _guards.beforeSave(account);
  }

  PersistedAccountCredentials? getByName(String accountName) =>
      _rows[accountName];
}
