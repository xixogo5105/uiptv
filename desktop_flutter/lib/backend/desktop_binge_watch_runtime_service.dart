import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'binge_watch_http.dart';
import 'binge_watch_session_http.dart';
import 'binge_watch_shelf_handler.dart';
import 'sqlite_database.dart';
import 'server_addressing.dart';

/// Production in-memory Binge Watch sessions backed by cached series rows.
class DesktopBingeWatchRuntimeService {
  DesktopBingeWatchRuntimeService({
    required this.database,
    required this.addressing,
    required Future<Response> Function(String token, String episodeId)
    resolvePlayerResponse,
  }) {
    final sessionHandler = BingeWatchSessionHttpHandler(
      accountExists: (id) => database.query(
        'SELECT id FROM Account WHERE id = ? LIMIT 1',
        [int.tryParse(id) ?? -1],
      ).isNotEmpty,
      lastWatchedEpisode: _lastWatchedEpisode,
      createSession: _create,
      buildPlaylistUrl: (token) =>
          '${addressing.loopbackUrl}/bingewatch.m3u8?token=${Uri.encodeQueryComponent(token)}',
    );
    _createSession = sessionHandler;
    _resolvePlayerResponse = resolvePlayerResponse;
    _shelfHandler = BingeWatchShelfHandler(
      playlist: DesktopBingeWatchPlaylistHandler(
        renderPlaylist: _renderPlaylist,
      ),
      entry: DesktopBingeWatchEntryHandler(resolveEpisode: _resolveEpisode),
    );
  }

  static const int maxRequestBodyBytes = 8 * 1024 * 1024;
  final SqliteDatabase database;
  final ServerAddressing addressing;
  final Map<String, _BingeSession> _sessions = {};
  late final BingeWatchSessionHttpHandler _createSession;
  late final BingeWatchShelfHandler _shelfHandler;
  late final Future<Response> Function(String token, String episodeId)
  _resolvePlayerResponse;

  Handler get playbackHandler => (request) {
    if (request.requestedUri.path == '/bingwatch' ||
        request.requestedUri.path.startsWith('/bingwatch/')) {
      return _handleEpisodeEntry(request);
    }
    return _shelfHandler.call(request);
  };

  Future<Response> _handleEpisodeEntry(Request request) async {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, headers: const {'Allow': 'GET, HEAD'});
    }
    final token = request.requestedUri.queryParameters['token']?.trim() ?? '';
    final episodeId =
        request.requestedUri.queryParameters['episodeId']?.trim() ?? '';
    if (token.isEmpty || episodeId.isEmpty ||
        _resolveEpisode(token, episodeId) == null) {
      return Response.notFound('Binge watch item not found.');
    }
    try {
      final response = await _resolvePlayerResponse(token, episodeId);
      if (response.statusCode != 200) return Response(response.statusCode);
      final body = await response.readAsString();
      final decoded = jsonDecode(body);
      final url = decoded is Map ? '${decoded['url'] ?? ''}'.trim() : '';
      if (url.isEmpty) return Response(502, body: 'Unable to resolve episode');
      return Response(307, headers: {'Location': url});
    } on Object {
      return Response(502, body: 'Unable to resolve episode');
    }
  }

  Map<String, String>? resolvePlayerEpisode({
    required String token,
    required String episodeId,
  }) {
    final session = _sessions[token];
    if (session == null || session.episodes.isEmpty) return null;
    final id = episodeId.trim().isEmpty
        ? session.episodes.first.channelId
        : episodeId.trim();
    final episode = session.episodes
        .where((item) => item.channelId == id)
        .firstOrNull;
    if (episode == null || _resolveEpisode(token, id) == null) return null;
    return {
      'accountId': session.accountId,
      'categoryId': session.categoryId,
      'seriesId': session.seriesId,
      'channelId': episode.channelId,
      'name': episode.name,
      'season': episode.season,
      'episodeNum': episode.episodeNumber,
      'cmd': episode.command,
    };
  }

  Future<Response> create(Request request) async {
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in request.read()) {
        if (chunk.length > maxRequestBodyBytes - bytes.length) {
          return _json(413, {
            'status': 'error',
            'message': 'Request body is too large',
          });
        }
        bytes.add(chunk);
      }
    } on Object {
      return _json(400, {'status': 'error', 'message': 'Invalid request body'});
    }
    final String body;
    try {
      body = utf8.decode(bytes.takeBytes());
    } on FormatException {
      return _json(400, {'status': 'error', 'message': 'Invalid request body'});
    }
    final result = _createSession.handle(method: request.method, body: body);
    return Response(
      result.statusCode,
      body: result.body,
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST,OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type,*',
      },
    );
  }

  String? _lastWatchedEpisode(
    String accountId,
    String categoryId,
    String seriesId,
  ) {
    final rows = database.query(
      "SELECT episodeId FROM SeriesWatchState WHERE accountId = ? "
      "AND mode = 'series' AND categoryId = ? AND seriesId = ? "
      'ORDER BY updatedAt DESC LIMIT 1',
      [accountId, categoryId, seriesId],
    );
    return rows.isEmpty ? null : rows.single['episodeId']?.toString();
  }

  String _create({
    required String accountId,
    required String seriesId,
    required String categoryId,
    required String season,
    required List<BingeWatchEpisodeInput> episodes,
    required String? lastWatchedEpisodeId,
  }) {
    int normalize(String raw) {
      final digits = raw.replaceAll(RegExp(r'\D'), '');
      return int.tryParse(digits) ?? 0;
    }

    final selected =
        episodes
            .where(
              (episode) =>
                  normalize(episode.season.isEmpty ? '1' : episode.season) ==
                  normalize(season),
            )
            .toList()
          ..sort((a, b) {
            final number = normalize(a.episodeNumber)
                .compareTo(normalize(b.episodeNumber));
            return number == 0
                ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
                : number;
          });
    if (selected.isEmpty) return '';
    var start = selected.indexWhere(
      (episode) => episode.channelId == lastWatchedEpisodeId,
    );
    if (start < 0) start = 0;
    final random = Random.secure();
    final token = List<int>.generate(24, (_) => random.nextInt(256));
    final key = base64Url.encode(token).replaceAll('=', '');
    _sessions[key] = _BingeSession(
      accountId: accountId,
      seriesId: seriesId,
      categoryId: categoryId,
      season: season,
      episodes: List.unmodifiable(selected.skip(start)),
    );
    return key;
  }

  String _renderPlaylist(String? token) {
    final session = token == null ? null : _sessions[token];
    if (session == null) return '';
    final playlist = StringBuffer('#EXTM3U\n');
    for (final episode in session.episodes) {
      final season = _number(episode.season, fallback: '1');
      final episodeNumber = _number(episode.episodeNumber, fallback: '-');
      playlist
        ..writeln('#EXTINF:-1,Season $season - Episode $episodeNumber')
        ..writeln(
          '${addressing.loopbackUrl}/bingwatch?token=${Uri.encodeQueryComponent(token!)}'
          '&episodeId=${Uri.encodeQueryComponent(episode.channelId)}',
        );
    }
    return playlist.toString();
  }

  String? _resolveEpisode(String token, String episodeId) {
    final session = _sessions[token];
    final episode = session?.episodes
        .where((item) => item.channelId == episodeId)
        .firstOrNull;
    final command = episode?.command.trim() ?? '';
    final uri = Uri.tryParse(command);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return null;
    }
    return command;
  }

  String _number(String value, {required String fallback}) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    return int.tryParse(digits)?.toString() ?? fallback;
  }

  Response _json(int status, Map<String, Object?> value) => Response(
    status,
    body: jsonEncode(value),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'POST,OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type,*',
    },
  );
}

class _BingeSession {
  const _BingeSession({
    required this.accountId,
    required this.seriesId,
    required this.categoryId,
    required this.season,
    required this.episodes,
  });

  final String accountId;
  final String seriesId;
  final String categoryId;
  final String season;
  final List<BingeWatchEpisodeInput> episodes;
}
