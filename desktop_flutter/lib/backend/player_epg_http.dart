import 'dart:convert';

import 'live_guide.dart';

typedef DesktopPlayerEpgProgramme = ({
  String title,
  String description,
  int start,
  int stop,
});
typedef DesktopPlayerEpgGuide = ({
  String channelName,
  DesktopPlayerEpgProgramme? now,
  DesktopPlayerEpgProgramme? next,
  List<DesktopPlayerEpgProgramme> programmes,
});
typedef DesktopPlayerEpgQuery = ({
  String bookmarkId,
  String providerChannelId,
  String channelName,
  String epgId,
});
typedef DesktopPlayerEpgLookup = DesktopPlayerEpgGuide Function(
  DesktopPlayerEpgQuery query,
);
typedef DesktopPlayerEpgResponse = ({
  int statusCode,
  Map<String, String> headers,
  String body,
});

class DesktopPlayerEpgHttpHandler {
  const DesktopPlayerEpgHttpHandler({
    required this.lookupGuide,
    this.isEnabled = _enabledByDefault,
  });

  final DesktopPlayerEpgLookup lookupGuide;
  final bool Function() isEnabled;

  static List<T> boundedSchedule<T>(
    List<T> programmes,
    String? requestedLimit,
  ) {
    var limit = 100;
    if (requestedLimit != null && requestedLimit.trim().isNotEmpty) {
      final parsed = int.tryParse(requestedLimit.trim());
      if (parsed != null) limit = parsed.clamp(1, 100);
    }
    if (programmes.length <= limit) return programmes;
    return programmes.sublist(0, limit);
  }

  DesktopPlayerEpgResponse handle(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final guide = isEnabled()
        ? lookupGuide((
            bookmarkId: query['bookmarkId'] ?? '',
            providerChannelId: query['providerChannelId'] ?? '',
            channelName: query['channelName'] ?? '',
            epgId: query['epgId'] ?? '',
          ))
        : (
            channelName: '',
            now: null,
            next: null,
            programmes: const <DesktopPlayerEpgProgramme>[],
          );
    final result = <String, Object?>{
      'channelName': guide.channelName,
      'now': _programmeJson(guide.now),
      'next': _programmeJson(guide.next),
    };
    if (query['details'] == '1') {
      result['programmes'] = boundedSchedule(
        guide.programmes,
        query['limit'],
      ).map(_programmeJson).toList(growable: false);
    }
    return (
      statusCode: 200,
      headers: const {'Cache-Control': 'no-store'},
      body: jsonEncode(result),
    );
  }

  static Map<String, Object?>? _programmeJson(
    DesktopPlayerEpgProgramme? programme,
  ) => programme == null
      ? null
      : {
          'title': programme.title,
          'description': programme.description,
          'start': programme.start,
          'stop': programme.stop,
        };
}

bool _enabledByDefault() => true;

class DesktopLiveGuideHttpHandler {
  const DesktopLiveGuideHttpHandler({
    required this.isEnabled,
    this.listRows = _emptyLiveGuideRows,
  });

  final bool Function() isEnabled;
  final List<LiveGuideRow> Function(String? accountId) listRows;

  static List<LiveGuideRow> _emptyLiveGuideRows(String? _) => const [];

  ({int statusCode, String body}) handle(String requestTarget) {
    final rows = isEnabled()
        ? listRows(Uri.parse(requestTarget).queryParameters['accountId'])
        : const <LiveGuideRow>[];
    return (
      statusCode: 200,
      body: jsonEncode(
        rows.map(
          (row) => {
            'accountId': row.accountId,
            'accountName': row.accountName,
            'nativePending': false,
            'nativeProvider': row.nativeProvider,
            'bookmarkId': row.bookmarkId,
            'channel': {
              'dbId': row.channel.dbId,
              'channelId': row.channel.channelId,
              'name': row.channel.name,
              'logo': row.channel.logo,
              'command': row.channel.command,
            },
            'programmes': row.programmes
                .map(DesktopPlayerEpgHttpHandler._programmeJson)
                .toList(growable: false),
          },
        ).toList(growable: false),
      ),
    );
  }
}
