import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:test/test.dart';

void main() {
  Account sampleAccount() => Account(
    accountName: 'Original',
    dbId: 'account-1',
    token: 'token-1',
    portalUrl: 'http://portal.example',
    action: AccountAction.itv,
    cacheEnabled: false,
    providerSettings: const {
      'username': 'user',
      'password': 'pass',
      'url': 'http://playlist.example',
      'macAddress': '00:1A:79:00:00:01',
      'serialNumber': 'serial',
      'deviceId1': 'device1',
      'deviceId2': 'device2',
      'signature': 'signature',
      'type': 'XTREME_API',
      'epg': 'epg',
      'm3u8Path': 'http://m3u.example/',
      'resolveChainAndDeepRedirects': true,
      'httpMethod': 'POST',
      'timezone': 'UTC',
    },
  );

  test('accountViewSnapshotsMutableAccountAndBuildsModeAdapter', () {
    final source = sampleAccount();
    final view = AccountView.from(source);

    source.accountName = 'Changed';
    source.action = AccountAction.vod;
    source.token = 'changed-token';

    final adapter = view.toAccount(AccountAction.series);

    expect(adapter.accountName, 'Original');
    expect(adapter.dbId, 'account-1');
    expect(adapter.token, 'token-1');
    expect(view.cacheEnabled, isFalse);
    expect(adapter.cacheEnabled, isFalse);
    expect(adapter.action, AccountAction.series);
    expect(source.action, AccountAction.vod);
  });

  test(
    'accountMediaContextPreservesSnapshotAndCreatesIndependentModeAdapters',
    () {
      final source = sampleAccount();
      final context = AccountMediaContext.from(
        source,
        action: AccountAction.vod,
      );

      source.portalUrl = 'http://changed.example';
      source.action = AccountAction.series;

      expect(context, isNotNull);
      final vod = context!.toAccount();
      final series = context.withAction(AccountAction.series).toAccount();

      expect(vod.portalUrl, 'http://portal.example');
      expect(vod.action, AccountAction.vod);
      expect(vod.cacheEnabled, isFalse);
      expect(series.action, AccountAction.series);
      expect(source.action, AccountAction.series);
    },
  );

  test('nullAccountProducesNoMediaContext', () {
    expect(AccountMediaContext.from(null), isNull);
  });
}
