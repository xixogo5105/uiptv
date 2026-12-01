import 'dart:async';

import 'package:desktop_flutter/backend/desktop_cache_reload_job_manager.dart';
import 'package:test/test.dart';

void main() {
  test('askPolicyPausesForDecisionThenContinuesTheActiveAccount', () async {
    final cache = _FakeCacheService(emitGlobalFailure: true);
    final manager = DesktopCacheReloadJobManager(cacheService: cache);
    final started = manager.start(const [
      ReloadAccount(
        dbId: 'account-1',
        accountName: 'manager-ask-account',
        url: 'http://same.test/xtreme',
        canIgnoreDomain: true,
      ),
    ], 'ask');

    final waiting = await manager.waitForStatus(
      started.jobId,
      'waiting_for_decision',
    );
    expect(waiting.pendingFailure!.accountName, 'manager-ask-account');
    expect(waiting.pendingFailure!.canIgnoreDomain, isTrue);
    expect(manager.decide(started.jobId, 'carryOn'), isTrue);

    final completed = await manager.waitForStatus(started.jobId, 'completed');
    expect(completed.accounts.single.status, 'done');
    expect(cache.reloadCalls, 1);
  });

  test('markBadAndIgnoreDomainSkipsLaterAccountsForTheSameProvider', () async {
    final cache = _FakeCacheService(emitGlobalFailure: true);
    final manager = DesktopCacheReloadJobManager(cacheService: cache);
    final started = manager.start(const [
      ReloadAccount(
        dbId: 'account-1',
        accountName: 'same-domain-one',
        url: 'http://same.test/xtreme',
        canIgnoreDomain: true,
      ),
      ReloadAccount(
        dbId: 'account-2',
        accountName: 'same-domain-two',
        url: 'https://same.test/xtreme',
        canIgnoreDomain: true,
      ),
    ], 'markBadIgnoreDomain');

    final completed = await manager.waitForStatus(started.jobId, 'completed');

    expect(cache.reloadCalls, 1);
    expect(completed.accounts[0].status, 'failed');
    expect(completed.accounts[1].status, 'skipped');
  });

  test(
    'counts censoring, retains cached count and refreshes account info',
    () async {
      final manager = DesktopCacheReloadJobManager(
        cacheService: _FakeCacheService(
          messages: const [
            'Censored Categories 2',
            'Censored Channels 3',
            'Found Channels 6',
          ],
        ),
        channelCountForAccount: (_) => 13,
        refreshAccountInfo: (_) => const {
          'expiryDate': '2030-01-01',
          'expiryState': 'ok',
          'accountStatus': 'active',
        },
      );
      final started = manager.start(const [
        ReloadAccount(
          dbId: 'account-1',
          accountName: 'parity-counts',
          url: 'file:///playlist.m3u',
          accountInfo: {'expiryDate': ''},
        ),
      ], 'ask');

      final completed = await manager.waitForStatus(started.jobId, 'completed');
      final result = completed.accounts.single;

      expect(result.status, 'done');
      expect(result.channelCount, 13);
      expect(result.fetchedChannelCount, 6);
      expect(result.censoredCategories, 2);
      expect(result.censoredChannels, 3);
      expect(result.accountInfo['expiryDate'], '2030-01-01');
    },
  );

  test(
    'preserves Java empty, yellow and fully censored result statuses',
    () async {
      final emptyManager = DesktopCacheReloadJobManager(
        cacheService: _FakeCacheService(messages: const []),
      );
      final empty = emptyManager.start(const [
        ReloadAccount(dbId: 'empty', accountName: 'empty', url: 'local'),
      ], 'ask');
      final emptyResult = (await emptyManager.waitForStatus(
        empty.jobId,
        'completed',
      )).accounts.single;
      expect(emptyResult.status, 'empty');
      expect(emptyResult.reasons, contains('No channels loaded.'));

      final yellowManager = DesktopCacheReloadJobManager(
        cacheService: _FakeCacheService(
          messages: const [
            'Reload failed: malformed provider response',
            'Found Channels 5',
          ],
        ),
        channelCountForAccount: (_) => 4,
      );
      final yellow = yellowManager.start(const [
        ReloadAccount(dbId: 'yellow', accountName: 'yellow', url: 'local'),
      ], 'ask');
      final yellowResult = (await yellowManager.waitForStatus(
        yellow.jobId,
        'completed',
      )).accounts.single;
      expect(yellowResult.status, 'yellow');
      expect(yellowResult.channelCount, 5);
      expect(yellowResult.fetchedChannelCount, 0);

      final censoredManager = DesktopCacheReloadJobManager(
        cacheService: _FakeCacheService(
          messages: const [
            'All channels removed by active censoring. Keeping existing cache.',
          ],
        ),
      );
      final censored = censoredManager.start(const [
        ReloadAccount(dbId: 'censored', accountName: 'censored', url: 'local'),
      ], 'ask');
      final censoredResult = (await censoredManager.waitForStatus(
        censored.jobId,
        'completed',
      )).accounts.single;
      expect(censoredResult.status, 'done');
    },
  );
}

class _FakeCacheService implements ReloadCacheService {
  _FakeCacheService({this.emitGlobalFailure = false, this.messages = const []});

  final bool emitGlobalFailure;
  final List<String> messages;
  var reloadCalls = 0;

  @override
  Future<void> reloadCacheWithPhases(
    ReloadAccount account,
    FutureOr<void> Function(String message) log,
  ) async {
    reloadCalls++;
    if (emitGlobalFailure) {
      await log(
        'Global Xtreme channel lookup failed (IOException). Falling back to category fetch.',
      );
    }
    for (final message in messages) {
      await log(message);
    }
    if (emitGlobalFailure) await log('Found Channels 5');
  }
}
