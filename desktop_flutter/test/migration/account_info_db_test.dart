import 'package:desktop_flutter/backend/account_info_repository.dart';
import 'package:test/test.dart';

void main() {
  test('AccountInfoDbTest saveAndLoadAccountInfoPersistsEnumAndFields', () {
    const info = PersistedAccountInfo(
      accountId: 'account-1',
      expireDate: '2027-02-16 00:00:00',
      accountStatus: PersistedAccountStatus.active,
      accountBalance: '10.50',
      tariffName: 'gold',
      tariffPlan: 'plan-1',
      defaultTimezone: 'Europe/Amsterdam',
      profileJson: '{"js":{"id":"1"}}',
      passHash: 'hash-pass',
      parentPasswordHash: 'hash-parent',
      passwordHash: 'hash-password',
      settingsPasswordHash: 'hash-settings',
      accountPagePasswordHash: 'hash-page',
      allowedStbTypesJson: '["mag250","mag270"]',
      allowedStbTypesForLocalRecordingJson: '["mag250"]',
      preferredStbType: 'mag270',
    );
    final repository = AccountInfoRepository();

    repository.save(info);

    final loaded = repository.getByAccountId('account-1');
    expect(loaded, isNotNull);
    expect(loaded!.accountStatus, PersistedAccountStatus.active);
    expect(loaded.expireDate, '2027-02-16 00:00:00');
    expect(loaded.tariffName, 'gold');
    expect(loaded.tariffPlan, 'plan-1');
    expect(loaded.defaultTimezone, 'Europe/Amsterdam');
    expect(loaded.profileJson, '{"js":{"id":"1"}}');
    expect(loaded.passHash, 'hash-pass');
    expect(loaded.parentPasswordHash, 'hash-parent');
    expect(loaded.passwordHash, 'hash-password');
    expect(loaded.settingsPasswordHash, 'hash-settings');
    expect(loaded.accountPagePasswordHash, 'hash-page');
    expect(loaded.allowedStbTypesJson, '["mag250","mag270"]');
    expect(loaded.allowedStbTypesForLocalRecordingJson, '["mag250"]');
    expect(loaded.preferredStbType, 'mag270');
  });
}
