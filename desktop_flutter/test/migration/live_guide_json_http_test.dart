import 'dart:convert';

import 'package:desktop_flutter/backend/live_guide_json_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpLiveGuideJsonServerTest', () {
    test('exposesProgrammeTimesAndKeepsLocalAndProviderIdsSeparate', () {
      final handler = LiveGuideJsonHttpHandler(
        listRows: (accountId) {
          expect(accountId, 'local-account');
          return const [
            LiveGuideJsonRow(
              accountId: 'local-account',
              channel: LiveGuideJsonChannel(
                dbId: 'local-17',
                channelId: 'BBCOne.uk',
              ),
              programmes: [
                LiveGuideJsonProgramme(title: 'News', start: 1000, stop: 2000),
              ],
            ),
          ];
        },
      );

      final response = handler.handle(
        method: 'GET',
        requestTarget: '/liveGuide?accountId=local-account',
      );

      expect(response.statusCode, 200);
      final rows = jsonDecode(response.body) as List<dynamic>;
      final row = rows.single as Map<String, dynamic>;
      final channel = row['channel'] as Map<String, dynamic>;
      expect(channel['dbId'], 'local-17');
      expect(channel['channelId'], 'BBCOne.uk');
      final programme = (row['programmes'] as List<dynamic>).single;
      expect(programme['title'], 'News');
      expect(programme['start'], 1000);
      expect(programme['stop'], 2000);
    });

    test('rejectsMutationMethods', () {
      final handler = LiveGuideJsonHttpHandler(listRows: (_) => const []);

      final response = handler.handle(
        method: 'POST',
        requestTarget: '/liveGuide',
      );

      expect(response.statusCode, 405);
    });
  });
}
