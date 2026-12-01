import 'dart:convert';

class LiveGuideJsonChannel {
  const LiveGuideJsonChannel({required this.dbId, required this.channelId});

  final String dbId;
  final String channelId;
}

class LiveGuideJsonProgramme {
  const LiveGuideJsonProgramme({
    required this.title,
    required this.start,
    required this.stop,
  });

  final String title;
  final int start;
  final int stop;
}

class LiveGuideJsonRow {
  const LiveGuideJsonRow({
    required this.accountId,
    required this.channel,
    required this.programmes,
  });

  final String accountId;
  final LiveGuideJsonChannel channel;
  final List<LiveGuideJsonProgramme> programmes;
}

typedef LiveGuideJsonResponse = ({int statusCode, String body});

class LiveGuideJsonHttpHandler {
  const LiveGuideJsonHttpHandler({required this.listRows});

  final List<LiveGuideJsonRow> Function(String? accountId) listRows;

  LiveGuideJsonResponse handle({
    required String method,
    required String requestTarget,
  }) {
    if (method.toUpperCase() != 'GET') return (statusCode: 405, body: '');
    final target = Uri.parse(requestTarget);
    final accountId = target.queryParameters['accountId'];
    final rows = listRows(accountId)
        .map(
          (row) => {
            'accountId': row.accountId,
            'channel': {
              'dbId': row.channel.dbId,
              'channelId': row.channel.channelId,
            },
            'programmes': row.programmes
                .map(
                  (programme) => {
                    'title': programme.title,
                    'start': programme.start,
                    'stop': programme.stop,
                  },
                )
                .toList(),
          },
        )
        .toList();
    return (statusCode: 200, body: jsonEncode(rows));
  }
}

