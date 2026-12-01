import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/epg_time_parser.dart';
import 'package:desktop_flutter/backend/live_guide.dart';
import 'package:test/test.dart';

void main() {
  Account owner({
    String type = 'XTREME_API',
    AccountAction action = AccountAction.itv,
  }) => Account(
    accountName: 'Account',
    dbId: 'account',
    token: null,
    portalUrl: '',
    action: action,
    cacheEnabled: true,
    providerSettings: {'type': type},
  );

  LiveGuide guide({
    bool Function()? enabled,
    Account? Function(String)? findAccount,
    Future<List<CatalogueChannel>> Function(String)? listLiveChannels,
    Future<List<EpgProgramme>> Function(Account, CatalogueChannel)? schedule,
  }) => LiveGuide(
    isEnabled: enabled ?? () => true,
    findAccount: findAccount ?? (_) => null,
    listLiveChannels: listLiveChannels ?? (_) async => [],
    schedule: schedule ?? (_, _) async => [],
  );

  test('listAndHydrateGuardDisabledAndMissingAccounts', () async {
    var enabledReads = 0;
    final disabled = guide(
      enabled: () {
        enabledReads++;
        return false;
      },
    );
    expect(await disabled.list(null), isEmpty);
    expect(enabledReads, greaterThan(0));

    final row = LiveGuideRow(
      accountId: 'missing',
      accountName: 'Missing',
      bookmarkId: 'bookmark',
      channel: CatalogueChannel(channelId: 'channel', name: ''),
    );
    final missing = guide(
      findAccount: (id) {
        expect(id, 'missing');
        return null;
      },
    );
    expect(await missing.hydrate(row), same(row));
    expect(await missing.list('missing'), isEmpty);
  });

  test('hydrateSchedulesLiveAccountAndVisibleFiltersRows', () async {
    final account = owner(action: AccountAction.vod);
    final station = CatalogueChannel(
      channelId: 'channel',
      dbId: 'channel-db',
      name: '',
    );
    final row = LiveGuideRow(
      accountId: 'account',
      accountName: 'Account',
      bookmarkId: '',
      channel: station,
    );
    final scheduled = <(Account, CatalogueChannel)>[];
    final engine = guide(
      findAccount: (id) => id == 'account' ? account : null,
      schedule: (account, channel) async {
        scheduled.add((account, channel));
        return [(title: 'Now', description: '', start: 0, stop: 100)];
      },
    );

    final ready = await engine.hydrate(row);

    expect(ready.programmes, hasLength(1));
    expect(account.action, AccountAction.itv);
    expect(scheduled, [(account, station)]);
  });

  test('listAccountMapsCatalogChannelsAndPublishesReadyRows', () async {
    final account = owner();
    final station = CatalogueChannel(channelId: 'channel', name: '');
    var enabledReads = 0;
    final engine = guide(
      enabled: () {
        enabledReads++;
        return true;
      },
      findAccount: (id) => id == 'account' ? account : null,
      listLiveChannels: (id) async {
        expect(id, 'account');
        return [station];
      },
    );
    final ready = <List<LiveGuideRow>>[];

    final rows = await engine.list('account', channelsReady: ready.add);

    expect(rows, hasLength(1));
    expect(ready.first, hasLength(1));
    expect(rows.single.nativeProvider, isTrue);
    expect(enabledReads, greaterThan(0));
  });

  test('bookmarkAndProviderHelpersHandleFallbackSnapshotsAndProviderTypes', () {
    final engine = guide();
    final bookmark = PlaybackBookmark(
      accountName: 'Account',
      categoryName: 'Live',
      channelId: 'provider-channel',
      channelName: 'Fallback name',
      command: 'cmd',
      portalUrl: 'http://portal',
      categoryId: 'cat',
      storedLogo: 'logo',
      channelJson: 'not-json',
    );

    final channel = engine.bookmarkChannel(bookmark);

    expect(channel.channelId, 'provider-channel');
    expect(channel.name, 'Fallback name');
    expect(channel.logo, 'logo');
    expect(engine.nativeProvider(owner(type: 'STALKER_PORTAL')), isTrue);
    expect(engine.nativeProvider(owner(type: 'M3U8_URL')), isFalse);
    expect(
      engine.bookmarkRow(
        bookmark: bookmark,
        account: null,
        action: AccountAction.vod,
        seen: {},
      ),
      isNull,
    );
  });
}
