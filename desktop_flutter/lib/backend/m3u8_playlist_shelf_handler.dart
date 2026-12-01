import 'package:shelf/shelf.dart';

import 'playback_playlist_application_contract.dart';

typedef PlaybackPlaylistBuilder = PlaybackPlaylistResultContract Function(
  String? accountId,
  String? categoryId,
  String? channelId,
);

/// Adapts the public single-channel `/playlist.m3u8` route to Shelf.
class M3u8PlaylistShelfHandler {
  const M3u8PlaylistShelfHandler({required this.buildPlaylist});

  final PlaybackPlaylistBuilder buildPlaylist;

  Response call(Request request) {
    final uri = request.requestedUri;
    if (uri.path != '/playlist.m3u8') return Response.notFound('');

    // Java builds the playlist before its shared response helper checks GET.
    final playlist = buildPlaylist(
      uri.queryParameters['accountId'],
      uri.queryParameters['categoryId'],
      uri.queryParameters['channelId'],
    );
    if (request.method != 'GET') {
      return Response(
        405,
        headers: const {'Allow': 'GET'},
      );
    }
    return Response(
      200,
      body: playlist.body,
      headers: const {
        'Content-Type': 'vnd.apple.mpegurl',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET',
        'Access-Control-Allow-Headers': '*',
      },
    );
  }
}
