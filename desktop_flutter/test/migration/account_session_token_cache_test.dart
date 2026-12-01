import 'package:desktop_flutter/backend/account_directory.dart';
import 'package:desktop_flutter/backend/stalker_series_channel_service.dart';
import 'package:test/test.dart';

void main() {
  group('AccountServiceSessionTokenCacheTest', () {
    test('syncSessionToken_hydratesTokenOnAllReadPaths', () {
      final directory = AccountDirectory(
        rows: const [
          AccountDirectoryRow(
            databaseId: 'token-row',
            accountName: 'token-cache-hydration',
            username: 'user',
          ),
        ],
      );

      final before = directory.getByName('token-cache-hydration')!;
      expect(before.isNotConnected, isTrue);
      directory.syncSessionToken('token-row', 'session-token-1');

      expect(
        directory.getByName('token-cache-hydration')!.token,
        'session-token-1',
      );
      expect(directory.getById('token-row')!.token, 'session-token-1');
      expect(
        directory.getAll()['token-cache-hydration']!.token,
        'session-token-1',
      );
    });

    test('syncSessionToken_withBlankToken_removesCachedSession', () {
      final directory = AccountDirectory(
        rows: const [
          AccountDirectoryRow(
            databaseId: 'token-row',
            accountName: 'token-cache-clear',
            username: 'user',
          ),
        ],
      );
      directory.syncSessionToken('token-row', 'session-token-2');
      expect(
        directory.getByName('token-cache-clear')!.token,
        'session-token-2',
      );

      directory.syncSessionToken('token-row', null);

      expect(directory.getByName('token-cache-clear')!.isNotConnected, isTrue);
    });

    test('save_andDeleteAll_invalidateSessionTokenCache', () {
      final directory = AccountDirectory(
        rows: const [
          AccountDirectoryRow(
            databaseId: 'token-row',
            accountName: 'token-cache-invalidate',
            username: 'user',
          ),
        ],
      );
      directory.syncSessionToken('token-row', 'session-token-3');
      expect(
        directory.getByName('token-cache-invalidate')!.token,
        'session-token-3',
      );

      directory.save(
        const AccountDirectoryRow(
          databaseId: 'token-row',
          accountName: 'token-cache-invalidate',
          username: 'updated-user',
        ),
      );
      expect(
        directory.getByName('token-cache-invalidate')!.isNotConnected,
        isTrue,
      );

      directory.syncSessionToken('token-row', 'session-token-4');
      directory.deleteAll();
      directory.save(
        const AccountDirectoryRow(
          databaseId: 'token-row-new',
          accountName: 'token-cache-invalidate',
          username: 'updated-user',
        ),
      );
      expect(
        directory.getByName('token-cache-invalidate')!.isNotConnected,
        isTrue,
      );
    });

    test('pinChangeKeepsResolvedPortalSessionAndLoadsFreshSeriesFromCache', () {
      final directory = AccountDirectory(rows: const []);
      const accountId = 'portal-session';
      directory.save(
        const AccountDirectoryRow(
          databaseId: accountId,
          accountName: 'token-cache-pin-change',
          username: 'user',
          serverPortalUrl: 'http://example.com/stalker_portal/server/load.php',
          action: 'series',
        ),
      );
      directory.syncSessionToken(accountId, 'session-token-pin-change');
      directory.save(
        const AccountDirectoryRow(
          databaseId: accountId,
          accountName: 'token-cache-pin-change',
          username: 'user',
          action: 'series',
          pinToTop: true,
        ),
      );

      final reloaded = directory.getById(accountId)!;
      expect(
        reloaded.serverPortalUrl,
        'http://example.com/stalker_portal/server/load.php',
      );
      expect(reloaded.token, 'session-token-pin-change');

      final handshake = _HandshakeSpy();
      final channels =
          StalkerSeriesChannelService(
            handshake: handshake,
            cachedChannels: const [
              CachedSeriesChannel(
                channelId: 'series-1',
                categoryDatabaseId: 'series-category-db-id',
                name: 'Cached Series',
                command: 'cmd://cached-series',
              ),
            ],
          ).get(
            providerCategoryId: 'provider-category-id',
            account: reloaded,
            categoryDatabaseId: 'series-category-db-id',
          );

      expect(channels.map((channel) => channel.channelId), ['series-1']);
      expect(handshake.connectCalls, 0);
    });
  });
}

class _HandshakeSpy implements StalkerHandshakeGateway {
  int connectCalls = 0;

  @override
  void connect(AccountDirectoryView account) {
    connectCalls++;
  }
}
