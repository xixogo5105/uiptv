import 'dart:convert';

import 'package:desktop_flutter/backend/desktop_api_v1_dtos.dart';
import 'package:test/test.dart';

void main() {
  const dtos = DesktopApiV1Dtos();

  group('HttpDesktopApiV1GatewayServerTest DTO privacy', () {
    test('accountsDoNotLeakPasswordsOrProviderSecrets', () {
      const account = DesktopApiV1AccountSummaryInput(
        databaseId: '1',
        accountName: 'safe-account',
        type: 'M3U8_URL',
        username: 'user',
        password: 'provider-password',
        providerUrl: 'http://provider.test',
        playlistUrl: 'http://provider.test/list.m3u8',
        providerToken: 'provider-token',
      );

      final response = [dtos.accountSummary(account)];
      final body = jsonEncode(response);

      expect(response, hasLength(1));
      expect(response.single['dbId'], '1');
      expect(body, isNot(contains('provider-password')));
      expect(body, isNot(contains('provider-token')));
      expect(body, isNot(contains('http://provider.test')));
    });

    test(
      'accountSummaryIncludesJavaFxCardDisplayDataWithoutProviderSecrets',
      () {
        const account = DesktopApiV1AccountSummaryInput(
          databaseId: '2',
          accountName: 'display-account',
          type: 'STALKER_PORTAL',
          username: 'user',
          password: 'provider-password',
          providerUrl: 'http://provider.test',
          typeDisplay: 'Stalker Portal',
          expiryDate: '14 Apr 27',
          expiryState: 'ok',
          categoryCount: 0,
          channelCount: 0,
          categoryCountDisplay: '0',
          channelCountDisplay: '0',
          pinSvgStemPath: 'm 1 2',
          pinSvgHeadPath: 'm 3 4',
        );

        final summary = dtos.accountSummary(account);
        final body = jsonEncode(summary);

        expect(summary['typeDisplay'], 'Stalker Portal');
        expect(summary['expiryDate'], '14 Apr 27');
        expect(summary['expiryState'], 'ok');
        expect(summary['categoryCount'], 0);
        expect(summary['channelCount'], 0);
        expect(summary['categoryCountDisplay'], '0');
        expect(summary['channelCountDisplay'], '0');
        expect((summary['pinSvgStemPath'] as String).startsWith('m '), isTrue);
        expect((summary['pinSvgHeadPath'] as String).startsWith('m '), isTrue);
        expect(body, isNot(contains('provider-password')));
        expect(body, isNot(contains('http://provider.test')));
      },
    );

    test('channelDtoExposesPlayabilityWithoutLeakingThePlaybackCommand', () {
      const playable = DesktopApiV1ChannelInput(
        providerChannelId: 'provider-channel',
        name: 'Station',
        playbackCommand: 'http://provider.test/stream?token=private',
      );
      const unavailable = DesktopApiV1ChannelInput(
        providerChannelId: 'unavailable-channel',
        name: 'Unavailable',
        playbackCommand: '',
      );

      final playableDto = dtos.channel(playable);
      final bookmarkedDto = dtos.channel(
        playable,
        bookmarkId: 'local-bookmark-id',
      );
      final unavailableDto = dtos.channel(unavailable);

      expect(playableDto['playable'], isTrue);
      expect(bookmarkedDto['isBookmarked'], isTrue);
      expect(bookmarkedDto['bookmarkId'], 'local-bookmark-id');
      expect(unavailableDto['playable'], isFalse);
      expect(jsonEncode(playableDto), isNot(contains('http://provider.test')));
      expect(playableDto, isNot(contains('cmd')));
    });
  });
}
