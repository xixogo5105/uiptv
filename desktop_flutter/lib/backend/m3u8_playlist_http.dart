class M3u8PlaylistRequest {
  const M3u8PlaylistRequest({
    required this.accountId,
    required this.categoryId,
    required this.channelId,
    required this.accountName,
    required this.channelName,
    required this.storedCommand,
    required this.playbackCommand,
  });

  final String accountId;
  final String categoryId;
  final String channelId;
  final String accountName;
  final String channelName;
  final String storedCommand;
  final String playbackCommand;
}

class M3u8PlaylistHttpResponse {
  const M3u8PlaylistHttpResponse({
    required this.statusCode,
    required this.contentType,
    required this.body,
    required this.restoredCommand,
  });

  final int statusCode;
  final String contentType;
  final String body;
  final String restoredCommand;
}

class M3u8PlaylistHttpHandler {
  const M3u8PlaylistHttpHandler();

  M3u8PlaylistHttpResponse handle(M3u8PlaylistRequest request) {
    final channelName = _sanitizeTitle(request.channelName);
    final body = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln(
        '#EXTINF:-1 tvg-id="${_escapeAttribute(request.accountId)}" '
        'tvg-name="${_escapeAttribute(channelName)}" '
        'group-title="${_escapeAttribute(request.accountName)}",$channelName',
      )
      ..writeln(request.playbackCommand);
    return M3u8PlaylistHttpResponse(
      statusCode: 200,
      contentType: 'vnd.apple.mpegurl',
      body: body.toString(),
      restoredCommand: request.storedCommand,
    );
  }

  String _sanitizeTitle(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();

  String _escapeAttribute(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').replaceAll('"', "'");
}
