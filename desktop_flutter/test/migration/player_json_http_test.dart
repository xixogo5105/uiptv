import 'package:desktop_flutter/backend/player_json_http.dart';
import 'package:test/test.dart';

void main() {
  const server = DesktopPlayerJsonHttpHandlers();

  group('HttpPlayerJsonServerTest', () {
    test('webPlayerResponseIncludesBackendMediaClassification', () {
      final response = DesktopPlayerResponse(
        url: 'http://provider/play/movie.php?id=1',
      );
      const media = DesktopPlayerMediaInfo(
        strategy: 'mpegts',
        formatName: 'mpegts',
        videoCodec: 'h264',
        audioCodec: 'aac',
        durationMs: 1234,
      );

      final json = server.buildJsonResponse(response, media);
      expect(json, contains('"mediaInfo"'));
      expect(json, contains('"strategy":"mpegts"'));
      expect(json, contains('"formatName":"mpegts"'));
      expect(json, contains('"videoCodec":"h264"'));
      expect(json, contains('"audioCodec":"aac"'));
      expect(json, contains('"durationMs":1234'));
    });

    test('playerResponseIncludesSafeAccountActionForPlaybackControls', () {
      final response = DesktopPlayerResponse(
        url: 'http://provider.test/private-stream',
        account: DesktopPlaybackAccount(
          action: 'vod',
          username: 'provider-user',
          password: 'provider-password',
        ),
      );

      final json = server.buildJsonResponse(response, null);
      expect(json, contains('"mode":"vod"'));
      expect(json, isNot(contains('provider-password')));
    });

    test('mediaInspectionOnlyRunsForResolvedVodAndSeriesEntries', () {
      final response = DesktopPlayerResponse(
        url: 'http://provider/play/movie.php?id=1',
      );
      expect(server.shouldInspectMedia(response, 'vod', ''), isTrue);
      expect(server.shouldInspectMedia(response, 'series', ''), isTrue);
      expect(server.shouldInspectMedia(response, 'itv', ''), isFalse);
      expect(
        server.shouldInspectMedia(
          response,
          'vod',
          'http://user-supplied/stream',
        ),
        isFalse,
      );
    });

    test('webPlaybackProcessing_proxiesWhenGlobalOrAccountSwitchIsEnabled', () {
      const account = DesktopPlaybackAccount();
      final globalEnabled = DesktopPlayerResponse(
        url: 'https://host/live/play/tokenized/9412',
        account: account,
      );
      server.applyWebPlaybackProcessing(
        globalEnabled,
        mode: 'itv',
        globalProxyEnabled: true,
        localServerUrl: 'http://127.0.0.1:9090',
      );
      expect(
        globalEnabled.url,
        startsWith('http://127.0.0.1:9090/proxy-stream?src='),
      );

      const accountEnabled = DesktopPlaybackAccount(webPlaybackProxy: true);
      final accountResponse = DesktopPlayerResponse(
        url: 'https://host/play/movie.php?id=1',
        account: accountEnabled,
      );
      server.applyWebPlaybackProcessing(
        accountResponse,
        mode: 'series',
        globalProxyEnabled: false,
        localServerUrl: 'http://127.0.0.1:9090',
      );
      expect(
        accountResponse.url,
        startsWith('http://127.0.0.1:9090/proxy-stream?src='),
      );

      final disabled = DesktopPlayerResponse(
        url: 'https://host/live/play/tokenized/9412',
        account: account,
      );
      server.applyWebPlaybackProcessing(
        disabled,
        mode: 'itv',
        globalProxyEnabled: false,
        localServerUrl: 'http://127.0.0.1:9090',
      );
      expect(disabled.url, 'https://host/live/play/tokenized/9412');

      final alreadyProxied = DesktopPlayerResponse(
        url: 'http://127.0.0.1:9090/proxy-stream?src=https%3A%2F%2Fhost%2Flive%2Findex.m3u8',
        account: account,
      );
      server.applyWebPlaybackProcessing(
        alreadyProxied,
        mode: 'itv',
        globalProxyEnabled: false,
        localServerUrl: 'http://127.0.0.1:9090',
      );
      expect(alreadyProxied.url, 'https://host/live/index.m3u8');

      expect(server.sanitizeParam(null), '');
      expect(server.sanitizeParam(' undefined '), '');
      expect(server.sanitizeParam(' value '), 'value');
    });

    test('strategyHintOnlyMarksUrlsThatAreAlreadyProxied', () {
      final response = DesktopPlayerResponse(
        url: 'http://host/live/play/12345',
        account: DesktopPlaybackAccount(webPlaybackProxy: true),
      );
      expect(response.url, 'http://host/live/play/12345');
      expect(server.determineStrategyHint(response), 'NATIVE');
    });

    test('privateHelpers_coverStrategyDrmClientDisconnectAndUrlPredicates', () {
      expect(server.resolveRequestedMode('/player/series', ''), 'series');
      expect(server.resolveRequestedMode('/player/vod', ''), 'vod');
      expect(server.resolveRequestedMode('/player/live', ''), 'itv');
      expect(server.resolveRequestedMode('/player/live', 'custom'), 'custom');

      final drm = DesktopPlayerResponse(
        url: 'http://stream.test/movie.mpd',
        drmType: 'widevine',
        clearKeysJson: '{"kid":"key"}',
        manifestType: 'dash',
      );
      expect(server.determineStrategyHint(drm), 'SHAKA');
      expect(server.hasDrmMetadata(drm), isTrue);

      final proxied = DesktopPlayerResponse(
        url: 'http://127.0.0.1:9090/proxy-stream?src=x',
      );
      expect(server.determineStrategyHint(proxied), 'NATIVE_PROXY');
      expect(
        server.determineStrategyHint(
          DesktopPlayerResponse(url: 'http://stream.test/movie.mp4'),
        ),
        'NATIVE',
      );

      final stalkerVod = DesktopPlayerResponse(
        url: 'http://portal.test/play/movie.php?type=movie&id=1',
        account: DesktopPlaybackAccount(action: 'vod'),
      );
      expect(server.determineStrategyHint(stalkerVod), 'NATIVE');
      final stalkerProxyEnabled = DesktopPlayerResponse(
        url: 'http://portal.test/play/movie.php?type=movie&id=1',
        account: DesktopPlaybackAccount(action: 'vod', webPlaybackProxy: true),
      );
      expect(server.determineStrategyHint(stalkerProxyEnabled), 'NATIVE');

      expect(server.parseClearKeysJson('{"kid":"key"}'), isNotNull);
      expect(server.parseClearKeysJson('{bad'), isNull);
      expect(
        server.isClientDisconnect(
          const DesktopPlayerIOException('connection reset by peer'),
        ),
        isTrue,
      );
      expect(server.isClientDisconnect(StateError('other')), isFalse);
    });

    test('handle_directPlayback_mergesRequestFields_andReturnsJson', () {
      const account = DesktopPlaybackAccount(
        action: 'itv',
        databaseId: 'acc-1',
      );
      const databaseChannel = DesktopPlaybackChannel(
        channelId: 'ch-1',
        categoryId: 'cat-1',
      );
      const request = DesktopPlayerHttpRequest(
        accountId: 'acc-1',
        categoryId: 'cat-1',
        channelId: 'ch-1',
        seriesId: 'series-7',
        mode: 'itv',
        name: 'Web Channel',
        logo: 'http://img/logo.png',
        command: 'http://cmd/stream',
        drmType: 'widevine',
        drmLicenseUrl: 'http://license',
        inputstreamAddon: 'inputstream.adaptive',
        manifestType: 'hls',
      );
      DesktopPlaybackAccount? playerAccount;
      DesktopPlaybackChannel? playerChannel;
      String? seriesId;
      String? episodeId = 'not-called';
      String? mode;

      final result = server.handleDirectPlayback(
        request,
        accountById: (id) => id == 'acc-1' ? account : null,
        liveChannelById: (id, category) =>
            id == 'ch-1' && category == 'cat-1' ? databaseChannel : null,
        vodChannelByCategory: (_, _, _) => null,
        vodChannelByAccount: (_, _) => null,
        player:
            (
              resolvedAccount,
              channel,
              requestedSeries,
              requestedEpisode,
              requestedMode,
            ) {
              playerAccount = resolvedAccount;
              playerChannel = channel;
              seriesId = requestedSeries;
              episodeId = requestedEpisode;
              mode = requestedMode;
              return DesktopPlayerResponse(
                url: 'http://stream.test/live.m3u8',
                drmType: 'widevine',
                drmLicenseUrl: 'http://license',
                clearKeysJson: '{"kid":"key"}',
                inputstreamAddon: 'inputstream.adaptive',
                manifestType: 'hls',
              );
            },
        encodeResponse: (_) =>
            '{"url":"http://stream.test/live.m3u8","drm":{"type":"widevine"}}',
      );

      expect(playerAccount?.action, 'itv');
      expect(playerAccount?.databaseId, 'acc-1');
      expect(account.action, 'itv');
      expect(playerChannel?.channelId, 'ch-1');
      expect(playerChannel?.categoryId, 'cat-1');
      expect(playerChannel?.name, 'Web Channel');
      expect(playerChannel?.logo, 'http://img/logo.png');
      expect(playerChannel?.command, 'http://cmd/stream');
      expect(playerChannel?.drmType, 'widevine');
      expect(playerChannel?.drmLicenseUrl, 'http://license');
      expect(playerChannel?.inputstreamAddon, 'inputstream.adaptive');
      expect(playerChannel?.manifestType, 'hls');
      expect(seriesId, 'series-7');
      expect(episodeId, isNull);
      expect(mode, '');
      expect(result.statusCode, 200);
      expect(result.body, contains('"url":"http://stream.test/live.m3u8"'));
      expect(result.body, contains('"drm"'));
      expect(result.body, contains('"type":"widevine"'));
    });

    test('handle_clientDisconnectWhileWritingResponse_isIgnored', () {
      final logs = <String>[];
      final statusCode = server.writeJsonResponse(
        body: '{"url":"http://stream.test/live.m3u8"}',
        writeBody: (_) => throw const DesktopPlayerIOException('Broken pipe'),
        logError: logs.add,
      );

      expect(statusCode, 200);
      expect(
        logs.where((log) => log.contains('HttpPlayerJsonServer failed')),
        isEmpty,
      );
    });

    test('handle_directVodPlayback_usesVodChannelLookup_whenRequestCategoryDiffers', () {
      const originalAccount = DesktopPlaybackAccount(
        action: 'itv',
        databaseId: 'acc-1525',
      );
      const vodChannel = DesktopPlaybackChannel(
        channelId: '9412',
        name: 'Shehzada - 2023',
        command: 'ffmpeg http://provider/live/play/token/9412',
      );
      const request = DesktopPlayerHttpRequest(
        accountId: 'acc-1525',
        categoryId: '359',
        channelId: '9412',
        mode: 'vod',
        name: 'Shehzada - 2023',
        command: 'eyJ0eXBlIjoibW92aWUiLCJzdHJlYW1faWQiOiI5NDEyIn0',
      );
      DesktopPlaybackAccount? playerAccount;
      DesktopPlaybackChannel? playerChannel;

      final result = server.handleDirectPlayback(
        request,
        accountById: (id) => id == 'acc-1525' ? originalAccount : null,
        liveChannelById: (_, _) => null,
        vodChannelByCategory: (_, _, _) => null,
        vodChannelByAccount: (id, accountId) =>
            id == '9412' && accountId == 'acc-1525' ? vodChannel : null,
        player: (account, channel, _, _, _) {
          playerAccount = account;
          playerChannel = channel;
          return DesktopPlayerResponse(
            url: 'http://provider/live/play/token/9412',
          );
        },
        encodeResponse: (response) => '{"url":"${response?.url}"}',
      );

      expect(originalAccount.action, 'itv');
      expect(playerAccount?.action, 'vod');
      expect(playerAccount?.databaseId, 'acc-1525');
      expect(
        playerChannel?.command,
        'ffmpeg http://provider/live/play/token/9412',
      );
      expect(result.statusCode, 200);
      expect(
        result.body,
        contains('"url":"http://provider/live/play/token/9412"'),
      );
    });
  });
}
