import 'dart:convert';

import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:desktop_flutter/backend/player_epg.dart';
import 'package:test/test.dart';

void main() {
  group('PlayerEpgCoverageTest', () {
    test('invalidQueriesAndDisabledGuideReturnEmptyResults', () async {
      final service = PlayerEpgApplicationService(
        isEnabled: () => false,
        nativeSchedule: (_, _) async =>
            throw StateError('disabled guide fetched'),
        nowMilliseconds: () => 0,
      );

      expect((await service.lookupGuide(null)).programmes, isEmpty);
      expect(
        (await service.lookup((
          accountId: 'a',
          channelId: 'b',
          categoryId: 'c',
          bookmarkId: '',
          providerChannelId: '',
          channelName: '',
          epgId: '',
        ))).channelName,
        '',
      );
      expect(
        await service.lookupSchedule((
          accountId: 'a',
          channelId: 'b',
          categoryId: 'c',
          bookmarkId: '',
          providerChannelId: '',
          channelName: '',
          epgId: '',
        )),
        isEmpty,
      );
    });

    test(
      'channelLookupResolvesDbIdsAndSummarizesCurrentNextAndMissingPrograms',
      () async {
        final account = Account(
          accountName: 'player',
          dbId: 'local-account',
          token: null,
          portalUrl: 'http://provider',
          action: AccountAction.itv,
          cacheEnabled: true,
          providerSettings: const {'type': 'XTREME_API'},
        );
        final channel = CatalogueChannel(
          dbId: 'local-channel',
          channelId: 'provider-channel',
          name: 'Sports One',
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        final programmes = [
          (
            title: 'Current',
            description: '',
            start: now - 1000,
            stop: now + 10000,
          ),
          (
            title: 'Next',
            description: '',
            start: now + 11000,
            stop: now + 20000,
          ),
        ];
        var scheduleCalls = 0;
        final service = PlayerEpgApplicationService(
          isEnabled: () => true,
          nativeSchedule: (receivedAccount, receivedChannel) async {
            scheduleCalls++;
            expect(receivedAccount, same(account));
            expect(receivedChannel, same(channel));
            return programmes;
          },
          nowMilliseconds: () => now,
        );

        final result = await service.current(account, channel);
        expect(result.channelName, 'Sports One');
        expect(result.now?.title, 'Current');
        expect(result.next?.title, 'Next');
        expect(result.guideStatus, 'AVAILABLE');
        expect(await service.schedule(account, channel), hasLength(2));
        expect(scheduleCalls, 2);

        final emptyGuide = PlayerEpgApplicationService(
          isEnabled: () => true,
          nativeSchedule: (_, _) async => const [],
          nowMilliseconds: () => now,
        );
        expect(
          (await emptyGuide.current(account, channel)).guideStatus,
          'NO_MATCH',
        );
      },
    );

    test(
      'playerGuideTranslatesLocalIdsAndRejectsAnotherAccountsCategory',
      () async {
        final account = Account(
          accountName: 'Live identity',
          dbId: 'local-account',
          token: null,
          portalUrl: 'http://provider',
          action: AccountAction.itv,
          cacheEnabled: true,
          providerSettings: const {'type': 'XTREME_API'},
        );
        final saved = CatalogueChannel(
          dbId: 'local-channel-row',
          channelId: 'provider-channel',
          categoryId: 'provider-category',
          name: 'Sports One',
        );
        final requests = <CatalogueChannel>[];
        final now = DateTime.now().millisecondsSinceEpoch;
        final programmes = [
          (
            title: 'Live identity news',
            description: '',
            start: now - 1000,
            stop: now + 60000,
          ),
        ];
        final service = PlayerEpgApplicationService(
          isEnabled: () => true,
          nativeSchedule: (_, channel) async {
            requests.add(channel);
            return programmes;
          },
          nowMilliseconds: () => now,
          accountByDatabaseId: (id) async =>
              id == account.dbId ? account : null,
          channelByDatabaseIds: (accountId, channelId, categoryId) async =>
              accountId == account.dbId &&
                  channelId == saved.dbId &&
                  categoryId == 'local-category'
              ? saved
              : null,
          categoryBelongsToAccount: (accountId, categoryId) =>
              accountId == account.dbId && categoryId == 'local-category',
        );

        final byLocalIds = await service.lookup((
          accountId: account.dbId,
          channelId: saved.dbId,
          categoryId: 'local-category',
          bookmarkId: '',
          providerChannelId: '',
          channelName: '',
          epgId: '',
        ));
        expect(byLocalIds.now?.title, 'Live identity news');

        final uncached = await service.lookup((
          accountId: account.dbId,
          channelId: '',
          categoryId: '',
          bookmarkId: '',
          providerChannelId: 'uncached-provider-channel',
          channelName: 'Uncached channel',
          epgId: 'guide-identity',
        ));
        expect(uncached.now?.title, 'Live identity news');
        expect(requests.last.channelId, 'uncached-provider-channel');
        expect(requests.last.name, 'Uncached channel');
        expect(
          jsonDecode(requests.last.extraJson!)['epg_channel_id'],
          'guide-identity',
        );

        final providerIdUsedAsLocalId = await service.lookup((
          accountId: account.dbId,
          channelId: saved.channelId,
          categoryId: 'local-category',
          bookmarkId: '',
          providerChannelId: '',
          channelName: '',
          epgId: '',
        ));
        expect(providerIdUsedAsLocalId.now, isNull);

        final anotherAccount = await service.lookup((
          accountId: 'another-account',
          channelId: saved.dbId,
          categoryId: 'local-category',
          bookmarkId: '',
          providerChannelId: '',
          channelName: '',
          epgId: '',
        ));
        expect(anotherAccount.now, isNull);
        expect(requests, hasLength(2));
      },
    );
  });
}
