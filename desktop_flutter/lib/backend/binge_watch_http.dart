typedef DesktopBingeWatchResponse = ({
  int statusCode,
  String body,
  String? location,
});
typedef DesktopBingeWatchPlaylistRenderer = String Function(String? token);
typedef DesktopBingeWatchEpisodeResolver = String? Function(
  String token,
  String episodeId,
);

class DesktopBingeWatchPlaylistHandler {
  const DesktopBingeWatchPlaylistHandler({required this.renderPlaylist});

  final DesktopBingeWatchPlaylistRenderer renderPlaylist;

  DesktopBingeWatchResponse handle(String requestTarget) {
    final uri = Uri.tryParse(requestTarget);
    final token = uri?.queryParameters['token'];
    if (token == null || token.trim().isEmpty) {
      return (statusCode: 404, body: '', location: null);
    }
    final playlist = renderPlaylist(token);
    if (playlist.trim().isEmpty) {
      return (statusCode: 404, body: '', location: null);
    }
    return (statusCode: 200, body: playlist, location: null);
  }
}

class DesktopBingeWatchEntryHandler {
  const DesktopBingeWatchEntryHandler({required this.resolveEpisode});

  final DesktopBingeWatchEpisodeResolver resolveEpisode;

  DesktopBingeWatchResponse handle({
    required String requestTarget,
    required String method,
  }) {
    final normalizedMethod = method.toUpperCase();
    if (normalizedMethod != 'GET' && normalizedMethod != 'HEAD') {
      return (statusCode: 405, body: '', location: null);
    }
    final uri = Uri.tryParse(requestTarget);
    final token = uri?.queryParameters['token'];
    final episodeId = uri?.queryParameters['episodeId'];
    if (token == null || token.trim().isEmpty ||
        episodeId == null || episodeId.trim().isEmpty) {
      return (statusCode: 404, body: '', location: null);
    }
    try {
      final url = resolveEpisode(token, episodeId);
      if (url == null || url.trim().isEmpty) {
        return (
          statusCode: 404,
          body: 'Binge watch item not found.',
          location: null,
        );
      }
      return (statusCode: 307, body: '', location: url);
    } catch (error) {
      return (
        statusCode: 502,
        body: 'Unable to resolve binge watch episode: '
            '${_bingeWatchErrorMessage(error)}',
        location: null,
      );
    }
  }
}

String _bingeWatchErrorMessage(Object error) {
  if (error is StateError) return error.message.toString();
  if (error is ArgumentError) {
    return error.message.toString();
  }
  return error.toString().replaceFirst(
    RegExp(r'^[A-Za-z_][A-Za-z0-9_.]*(Exception|Error):\s*'),
    '',
  );
}
