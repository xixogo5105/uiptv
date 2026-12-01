import 'package:desktop_flutter/backend/playback_playlist_application_contract.dart';
import 'package:test/test.dart';

void main() {
  group('PlaybackApplicationServiceTest', () {
    test(
      'buildPlaylist_decodesCommandRefreshesTokenAndRestoresOriginalCommand',
      () {
        final service = _service(
          account: const PlaybackPlaylistAccount(
            id: 'acc-1',
            name: 'Demo Account',
            cacheEnabled: true,
          ),
          channel: PlaybackPlaylistChannel(
            id: 'ch-1',
            name: 'Movie "One", HD',
            command: 'http%3A%2F%2Fprovider.test%2Fencoded.m3u8',
          ),
        );
        final result = service.buildPlaylist(
          const PlaybackPlaylistRequestContract(
            accountId: 'acc-1',
            categoryId: 'cat-1',
            channelId: 'ch-1',
          ),
        );
        expect(service.handshakeRefreshInvoked, isTrue);
        expect(service.playerResolutionInvoked, isTrue);
        expect(
          service.originalChannelCommandAfterBuild,
          'http%3A%2F%2Fprovider.test%2Fencoded.m3u8',
        );
        expect(result.filename, 'acc-1-cat-1-ch-1.m3u8');
        expect(result.body, startsWith('#EXTM3U\n#EXTINF:-1'));
        expect(result.body, contains('tvg-id="acc-1"'));
        expect(result.body, contains('group-title="Demo Account"'));
        expect(result.body, contains('http://stream.test/live.m3u8'));
      },
    );

    test('buildPlaylistLoadsLiveChannelWhenCachingIsDisabled', () {
      final service = _service(
        account: const PlaybackPlaylistAccount(
          id: 'acc-live',
          name: 'Live Account',
          cacheEnabled: false,
        ),
        channel: PlaybackPlaylistChannel(
          id: 'ch-live',
          name: 'Live Channel',
          command: 'http%3A%2F%2Fprovider.test%2Flive.m3u8',
        ),
      );
      final result = service.buildPlaylist(
        const PlaybackPlaylistRequestContract(
          accountId: 'acc-live',
          categoryId: 'provider-cat',
          channelId: 'ch-live',
        ),
      );
      expect(service.liveProviderLookupInvoked, isTrue);
      expect(service.cachedChannelLookupInvoked, isFalse);
      expect(service.playerResolutionInvoked, isTrue);
      expect(result.body, contains('http://stream.test/live.m3u8'));
    });
  });
}

PlaybackPlaylistApplicationContract _service({
  required PlaybackPlaylistAccount account,
  required PlaybackPlaylistChannel channel,
}) =>
    PlaybackPlaylistApplicationContract(
      getAccountById: (id) => id == account.id ? account : null,
      getCachedChannel: (channelId, _) =>
          channelId == channel.id ? channel : null,
      getLiveChannel: (_, channelId, _) =>
          channelId == channel.id ? channel : null,
      hardRefreshHandshake: (_) {},
      resolvePlayer: (_, _) => 'http://stream.test/live.m3u8',
    );
