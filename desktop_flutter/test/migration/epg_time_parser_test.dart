import 'dart:convert';

import 'package:desktop_flutter/backend/epg_time_parser.dart';
import 'package:test/test.dart';

void main() {
  const parser = EpgTimeParser();

  int epoch(String timestamp) =>
      DateTime.parse(timestamp).millisecondsSinceEpoch;

  test(
    'absoluteTimesNeverReceiveAnAdditionalAccountOrDaylightSavingOffset',
    () {
      for (final timestamp in [
        '2026-07-15T01:15:00Z',
        '2026-01-15T01:15:00Z',
      ]) {
        final expected = epoch(timestamp);
        for (final zone in [
          'Europe/London',
          'Asia/Kolkata',
          'America/New_York',
        ]) {
          expect(parser.providerTime(timestamp, zone), expected);
          expect(parser.providerTime(expected.toString(), zone), expected);
          expect(
            parser.providerTime((expected ~/ 1000).toString(), zone),
            expected,
          );
        }
      }
      expect(
        parser.providerTime('2026-07-15 01:15:00+01:00', 'Asia/Kolkata'),
        epoch('2026-07-15T00:15:00Z'),
      );
      expect(
        parser.xmltvTime('20260715011500 +0100')?.millisecondsSinceEpoch,
        epoch('2026-07-15T00:15:00Z'),
      );
      expect(
        parser.xmltvTime('20260115011500 +0000')?.millisecondsSinceEpoch,
        epoch('2026-01-15T01:15:00Z'),
      );
    },
  );

  test('providerLocalDatesUseSourceZoneIncludingDstAndAcceptIsoLocalTime', () {
    const cases = {
      '2026-07-15T01:15:00': '2026-07-15T00:15:00Z',
      '2026-01-15 01:15:00': '2026-01-15T01:15:00Z',
      '2026-10-25T01:30:00+01:00': '2026-10-25T00:30:00Z',
      '2026-10-25T01:30:00+00:00': '2026-10-25T01:30:00Z',
    };
    for (final fixture in cases.entries) {
      expect(
        parser.providerTime(fixture.key, 'Europe/London'),
        epoch(fixture.value),
      );
    }
  });

  test('invalidPreferredTimestampsFallBackToValidDatesAndPortalEndTimes', () {
    const startText = '2026-07-15T07:00:00Z';
    final start = epoch(startText);
    final stop = start + 3600000;
    final payload = jsonEncode({
      'epg_listings': [
        {
          'title': 'Actual movie',
          'start_timestamp': 0,
          'start': startText,
          'stop_timestamp': 'null',
          'time_to': stop ~/ 1000,
        },
      ],
    });

    final result = parser.parseProviderProgrammes(
      payload,
      encoded: false,
      sourceTimezone: 'Asia/Kolkata',
      channelId: 'station',
      nowMilliseconds: start + 60000,
    );

    expect(result, hasLength(1));
    expect(result.single.start, start);
    expect(result.single.stop, stop);
  });

  test('providerDeclaredTimezoneOverridesUtcFallbackForNaiveDates', () {
    final start = epoch('2026-07-15T07:00:00Z');
    final result = parser.parseProviderProgrammes(
      '''
{
  "server_info":{"timezone":"Asia/Kolkata"},
  "epg_listings":[
    {"title":"Source programme","start":"2026-07-15 12:30:00","end":"2026-07-15 13:30:00"}
  ]
}
''',
      encoded: false,
      sourceTimezone: 'UTC',
      channelId: 'station',
      nowMilliseconds: start + 60000,
    );

    expect(result.first.start, start);
    expect(result.first.stop, start + 3600000);
  });
}
