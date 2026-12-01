import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:test/test.dart';

void main() {
  Account populatedAccount({
    AccountAction action = AccountAction.vod,
    Map<String, Object?> extraSettings = const {},
  }) => Account(
    accountName: 'Account One',
    dbId: 'account-db-id',
    token: 'session-token',
    portalUrl: 'http://example.com/stalker_portal/server/load.php',
    action: action,
    cacheEnabled: false,
    providerSettings: {
      'username': 'user-1',
      'password': 'pass-1',
      'url': 'http://example.com/c/',
      'macAddress': '00:1A:79:AA:AA:AA',
      'macAddressList': '00:1A:79:AA:AA:AA,00:1A:79:BB:BB:BB',
      'serialNumber': 'serial-1',
      'deviceId1': 'device-1',
      'deviceId2': 'device-2',
      'signature': 'signature-1',
      'type': 'STALKER_PORTAL',
      'epg': 'epg-1',
      'm3u8Path': 'playlist-1',
      'pinToTop': true,
      'httpMethod': 'POST',
      'timezone': 'Europe/Amsterdam',
      'resolveChainAndDeepRedirects': true,
      ...extraSettings,
    },
  );

  test(
    'detachedCopy_copiesEveryField_soReloadCanMutateWithoutAffectingCaller',
    () {
      final source = populatedAccount(
        extraSettings: {
          'parentalLock': false,
          'xtremeCredentialsJson': '[{"username":"u","password":"p"}]',
        },
      );

      final copy = AccountCopy.detached(source);

      expect(copy, isNotNull);
      expect(copy, isNot(same(source)));
      expect(copy!.portalUrl, source.portalUrl);
      expect(copy.action, source.action);
      expect(copy.accountName, source.accountName);
      expect(copy.dbId, source.dbId);
      expect(copy.token, source.token);
      expect(copy.cacheEnabled, source.cacheEnabled);
      for (final field in source.providerSettings.entries) {
        expect(
          copy.providerSettings[field.key],
          field.value,
          reason: field.key,
        );
      }
    },
  );

  test('detachedCopy_isolatesTransientReloadMutations_fromTheSource', () {
    final source = populatedAccount(
      extraSettings: {
        'parentalLock': false,
        'xtremeCredentialsJson': '[{"username":"u","password":"p"}]',
      },
    );
    final originalToken = source.token;
    final originalAction = source.action;

    final copy = AccountCopy.detached(source)!;
    copy.token = null;
    copy.token = 'rotated-token';
    copy.action = AccountAction.vod;
    copy.action = AccountAction.series;
    copy.portalUrl = 'http://portal.example/load.php';

    expect(source.token, originalToken);
    expect(source.action, originalAction);
    expect(
      source.portalUrl,
      'http://example.com/stalker_portal/server/load.php',
    );
  });

  test('detachedCopy_returnsNull_whenSourceIsNull', () {
    expect(AccountCopy.detached(null), isNull);
  });

  test('copyForMac_buildsTransientCloneForRequestedMac', () {
    final source = populatedAccount(action: AccountAction.series);

    final copy = AccountCopy.forMac(source, '00:1A:79:CC:CC:CC');

    expect(copy.providerSettings['macAddress'], '00:1A:79:CC:CC:CC');
    expect(copy.accountName, source.accountName);
    expect(
      copy.providerSettings['macAddressList'],
      '00:1A:79:AA:AA:AA,00:1A:79:BB:BB:BB,00:1A:79:CC:CC:CC',
    );
    for (final key in [
      'username',
      'password',
      'url',
      'serialNumber',
      'deviceId1',
      'deviceId2',
      'signature',
      'httpMethod',
      'timezone',
    ]) {
      expect(
        copy.providerSettings[key],
        source.providerSettings[key],
        reason: key,
      );
    }
    expect(copy.action, source.action);
    expect(copy.portalUrl, source.portalUrl);
    expect(copy.cacheEnabled, source.cacheEnabled);
    expect(copy.dbId, isNull);
    expect(copy.token, isNull);
    expect(copy.isNotConnected, isTrue);
  });
}
