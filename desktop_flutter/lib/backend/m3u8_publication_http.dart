import 'dart:convert';

import 'player_url_resolution.dart';

class IptvM3u8HttpResponse {
  const IptvM3u8HttpResponse({
    required this.statusCode,
    required this.contentType,
    required this.body,
  });

  final int statusCode;
  final String contentType;
  final String body;
}

class IptvM3u8PublicationHandler {
  const IptvM3u8PublicationHandler({required this.getPublishedPlaylist});

  final String Function(String? requestHost) getPublishedPlaylist;

  IptvM3u8HttpResponse handle({
    required String requestPath,
    String? requestHost,
  }) {
    final path = requestPath.split('?').first;
    final contentType = path.endsWith('.m3u8') || path.endsWith('.m3u')
        ? 'vnd.apple.mpegurl'
        : null;
    if (contentType == null) {
      return const IptvM3u8HttpResponse(
        statusCode: 404,
        contentType: 'text/plain; charset=utf-8',
        body: '',
      );
    }
    return IptvM3u8HttpResponse(
      statusCode: 200,
      contentType: contentType,
      body: getPublishedPlaylist(requestHost),
    );
  }
}

class PublishedM3u8Bookmark {
  const PublishedM3u8Bookmark({
    required this.databaseId,
    required this.accountId,
    required this.accountName,
    required this.categoryTitle,
    required this.channelName,
    required this.storedCommand,
    this.seriesJson,
    this.channelJson,
    this.vodJson,
    this.resolveAccountOverride = false,
  });

  final String databaseId;
  final String accountId;
  final String accountName;
  final String categoryTitle;
  final String channelName;
  final String storedCommand;
  final String? seriesJson;
  final String? channelJson;
  final String? vodJson;
  final bool resolveAccountOverride;
}

class PublishedM3u8BookmarkEntryResponse {
  const PublishedM3u8BookmarkEntryResponse({
    required this.statusCode,
    required this.location,
    required this.body,
    required this.activityDescription,
  });

  final int statusCode;
  final String? location;
  final String body;
  final String? activityDescription;
}

class PublishedM3u8BookmarkEntryHandler {
  const PublishedM3u8BookmarkEntryHandler({
    required this.findBookmark,
    required this.resolveMasterPlaylist,
    required this.globalResolutionEnabled,
  });

  final PublishedM3u8Bookmark? Function(String databaseId) findBookmark;
  final bool Function(PublishedM3u8Bookmark bookmark) globalResolutionEnabled;
  final String? Function(String playlistUrl) resolveMasterPlaylist;

  PublishedM3u8BookmarkEntryResponse handle({
    required String method,
    required String requestTarget,
  }) {
    final verb = method.toUpperCase();
    if (verb != 'GET' && verb != 'HEAD') {
      return const PublishedM3u8BookmarkEntryResponse(
        statusCode: 405,
        location: null,
        body: '',
        activityDescription: null,
      );
    }
    final bookmarkId = Uri.parse(requestTarget).queryParameters['bookmarkId'];
    if (bookmarkId == null || bookmarkId.trim().isEmpty) {
      return const PublishedM3u8BookmarkEntryResponse(
        statusCode: 404,
        location: null,
        body: '',
        activityDescription: null,
      );
    }
    final bookmark = findBookmark(bookmarkId);
    if (bookmark == null) {
      return const PublishedM3u8BookmarkEntryResponse(
        statusCode: 404,
        location: null,
        body: '',
        activityDescription: null,
      );
    }

    var url = _publishedBookmarkUrl(bookmark);
    if (url.isEmpty) {
      return PublishedM3u8BookmarkEntryResponse(
        statusCode: 502,
        location: null,
        body: 'Unable to resolve bookmark playback.',
        activityDescription: _publishedBookmarkActivity(bookmark),
      );
    }
    if (bookmark.resolveAccountOverride || globalResolutionEnabled(bookmark)) {
      try {
        final resolved = resolveMasterPlaylist(url);
        if (resolved != null && resolved.trim().isNotEmpty) {
          url = resolved.trim();
        }
      } on Exception {
        // Keep the saved provider URL when optional manifest resolution fails.
      }
    }
    return PublishedM3u8BookmarkEntryResponse(
      statusCode: 307,
      location: url,
      body: '',
      activityDescription: _publishedBookmarkActivity(bookmark),
    );
  }
}

String _publishedBookmarkUrl(PublishedM3u8Bookmark bookmark) {
  for (final snapshot in [
    bookmark.seriesJson,
    bookmark.channelJson,
    bookmark.vodJson,
  ]) {
    final fromSnapshot = _commandFromSnapshot(snapshot);
    if (fromSnapshot.isNotEmpty) return fromSnapshot;
  }
  var command = bookmark.storedCommand.trim();
  try {
    command = Uri.decodeComponent(command);
  } on FormatException {
    // Keep malformed percent escapes as provider text for the normalizer.
  }
  return const PlayerUrlResolution().extractPlayableUrl(command).trim();
}

String _commandFromSnapshot(String? snapshot) {
  if (snapshot == null || snapshot.trim().isEmpty) return '';
  try {
    final decoded = jsonDecode(snapshot);
    if (decoded is! Map) return '';
    final command = decoded['cmd'] ?? decoded['command'] ?? decoded['url'];
    if (command == null || command.toString().trim().isEmpty) return '';
    var value = command.toString().trim();
    try {
      value = Uri.decodeComponent(value);
    } on FormatException {
      // Preserve the original value if it contains malformed escaping.
    }
    return const PlayerUrlResolution().extractPlayableUrl(value).trim();
  } on FormatException {
    return '';
  }
}

String _publishedBookmarkActivity(PublishedM3u8Bookmark bookmark) {
  final result = StringBuffer('Played published M3U entry');
  if (bookmark.channelName.trim().isNotEmpty) {
    result.write(' "${bookmark.channelName.trim()}"');
  }
  if (bookmark.accountName.trim().isNotEmpty) {
    result.write(' from account "${bookmark.accountName.trim()}"');
  }
  if (bookmark.categoryTitle.trim().isNotEmpty) {
    result.write(' in category "${bookmark.categoryTitle.trim()}"');
  }
  return result.toString();
}

typedef BingeWatchPlaylistItem = ({
  String episodeName,
  String season,
  String episodeNumber,
});

class BingeWatchPlaylistHttpResponse {
  const BingeWatchPlaylistHttpResponse({
    required this.statusCode,
    required this.body,
    required this.activityDescription,
  });

  final int statusCode;
  final String body;
  final String? activityDescription;
}

class BingeWatchPlaylistHttpHandler {
  const BingeWatchPlaylistHttpHandler({
    required this.renderPlaylist,
    required this.listItems,
  });

  final String Function(String token) renderPlaylist;
  final List<BingeWatchPlaylistItem> Function(String token) listItems;

  BingeWatchPlaylistHttpResponse handle(String requestTarget) {
    final token = Uri.parse(requestTarget).queryParameters['token'] ?? '';
    if (token.trim().isEmpty) {
      return const BingeWatchPlaylistHttpResponse(
        statusCode: 404,
        body: '',
        activityDescription: null,
      );
    }
    final playlist = renderPlaylist(token);
    if (playlist.trim().isEmpty) {
      return const BingeWatchPlaylistHttpResponse(
        statusCode: 404,
        body: '',
        activityDescription: null,
      );
    }
    final items = listItems(token);
    final first = items.isEmpty ? null : items.first;
    final target = first == null
        ? ''
        : _bingeWatchTarget(
            first.episodeName,
            first.season,
            first.episodeNumber,
          );
    final count = items.isEmpty
        ? ''
        : ' containing ${items.length} '
              '${items.length == 1 ? 'episode' : 'episodes'}';
    return BingeWatchPlaylistHttpResponse(
      statusCode: 200,
      body: playlist,
      activityDescription:
          'Downloaded a binge-watch playlist'
          '${target.isEmpty ? '' : ' starting with $target'}$count',
    );
  }
}

typedef BingeWatchResolvedEpisode = ({
  String url,
  String episodeName,
  String season,
  String episodeNumber,
});

class BingeWatchEpisodeHttpResponse {
  const BingeWatchEpisodeHttpResponse({
    required this.statusCode,
    required this.location,
    required this.activityDescription,
  });

  final int statusCode;
  final String? location;
  final String? activityDescription;
}

class BingeWatchEpisodeHttpHandler {
  const BingeWatchEpisodeHttpHandler({required this.resolveEpisode});

  final BingeWatchResolvedEpisode? Function(String token, String episodeId)
  resolveEpisode;

  BingeWatchEpisodeHttpResponse handle({
    required String method,
    required String requestTarget,
  }) {
    final verb = method.toUpperCase();
    if (verb != 'GET' && verb != 'HEAD') {
      return const BingeWatchEpisodeHttpResponse(
        statusCode: 405,
        location: null,
        activityDescription: null,
      );
    }
    final query = Uri.parse(requestTarget).queryParameters;
    final token = query['token'] ?? '';
    final episodeId = query['episodeId'] ?? '';
    if (token.trim().isEmpty || episodeId.trim().isEmpty) {
      return const BingeWatchEpisodeHttpResponse(
        statusCode: 404,
        location: null,
        activityDescription: null,
      );
    }
    final episode = resolveEpisode(token, episodeId);
    if (episode == null || episode.url.trim().isEmpty) {
      return const BingeWatchEpisodeHttpResponse(
        statusCode: 404,
        location: null,
        activityDescription: null,
      );
    }
    final target = _bingeWatchTarget(
      episode.episodeName,
      episode.season,
      episode.episodeNumber,
    );
    return BingeWatchEpisodeHttpResponse(
      statusCode: 307,
      location: episode.url,
      activityDescription:
          'Played binge-watch episode${target.isEmpty ? '' : ' $target'}',
    );
  }
}

String _bingeWatchTarget(String? episode, String? season, String? number) {
  final details = <String>[];
  if (season?.trim().isNotEmpty == true) {
    details.add('Season ${season!.trim()}');
  }
  if (number?.trim().isNotEmpty == true) {
    details.add('Episode ${number!.trim()}');
  }
  final name = episode?.trim() ?? '';
  if (name.isNotEmpty) {
    return '"$name"${details.isEmpty ? '' : ' (${details.join(', ')})'}';
  }
  return details.join(', ');
}

