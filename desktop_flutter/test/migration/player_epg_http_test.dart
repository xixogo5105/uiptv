import 'dart:convert';

import 'package:desktop_flutter/backend/player_epg_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpPlayerEpgJsonServerTest', () {
    test('programmeDetailResponsesRespectClientLimitAndHardMaximum', () {
      final programmes = List.generate(
        250,
        (index) => (
          title: 'Programme $index',
          description: '',
          start: index,
          stop: index + 1,
        ),
      );

      expect(
        DesktopPlayerEpgHttpHandler.boundedSchedule(programmes, '24'),
        hasLength(24),
      );
      expect(
        DesktopPlayerEpgHttpHandler.boundedSchedule(programmes, '1000'),
        hasLength(100),
      );
      expect(
        DesktopPlayerEpgHttpHandler.boundedSchedule(programmes, 'invalid'),
        hasLength(100),
      );
      expect(
        DesktopPlayerEpgHttpHandler.boundedSchedule(programmes, '0'),
        hasLength(1),
      );
    });

    test('directEndpointsRespectDefaultOffEvenWithMalformedIds', () {
      var playerGuideLookups = 0;
      final playerHandler = DesktopPlayerEpgHttpHandler(
        isEnabled: () => false,
        lookupGuide: (_) {
          playerGuideLookups++;
          return (
            channelName: '',
            now: null,
            next: null,
            programmes: const <DesktopPlayerEpgProgramme>[],
          );
        },
      );
      final liveGuideHandler = DesktopLiveGuideHttpHandler(
        isEnabled: () => false,
      );

      final liveResponse = liveGuideHandler.handle(
        '/liveGuide?accountId=missing&visibleIds=1,2',
      );
      final liveRows = jsonDecode(liveResponse.body) as List<dynamic>;
      expect(liveRows, isEmpty);

      final playerResponse = playerHandler.handle(
        '/playerEpg?accountId=missing&channelId=local-row&categoryId=invalid',
      );
      final playerJson =
          jsonDecode(playerResponse.body) as Map<String, dynamic>;
      expect(playerJson['now'], isNull);
      expect(playerJson['next'], isNull);
      expect(playerGuideLookups, 0);
    });

    test('oneLiveRequestReturnsSummaryAndDetailsWithoutCaching', () {
      const current = (
        title: 'Current',
        description: 'Description',
        start: 100,
        stop: 200,
      );
      const next = (
        title: 'Next',
        description: 'Next description',
        start: 200,
        stop: 300,
      );
      DesktopPlayerEpgQuery? capturedQuery;
      var lookupCalls = 0;
      final handler = DesktopPlayerEpgHttpHandler(
        lookupGuide: (query) {
          lookupCalls++;
          capturedQuery = query;
          return (
            channelName: 'Test',
            now: current,
            next: next,
            programmes: const [current, next],
          );
        },
      );

      final response = handler.handle(
        '/playerEpg?bookmarkId=bookmark-one&providerChannelId=provider-one&channelName=Test%20TV&epgId=xml-one&details=1',
      );
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      expect((json['now'] as Map)['description'], 'Description');
      expect(json['programmes'], hasLength(2));
      expect(response.headers['Cache-Control'], 'no-store');
      expect(lookupCalls, 1);
      expect(capturedQuery?.bookmarkId, 'bookmark-one');
      expect(capturedQuery?.providerChannelId, 'provider-one');
      expect(capturedQuery?.channelName, 'Test TV');
      expect(capturedQuery?.epgId, 'xml-one');
    });
  });
}
