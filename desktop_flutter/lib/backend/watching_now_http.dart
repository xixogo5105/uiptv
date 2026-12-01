import 'dart:convert';

typedef WatchingNowEpisode = ({
  String channelId,
  String name,
  String command,
  String season,
  String episodeNumber,
});
typedef WatchingNowEpisodesResponse = ({int statusCode, String body});

/// Read-only HTTP projection of cached or saved watching-now episodes.
class WatchingNowSeriesEpisodesHttpHandler {
  const WatchingNowSeriesEpisodesHttpHandler({
    required this.cachedEpisodes,
    required this.snapshotEpisodes,
    required this.isWatched,
  });

  final List<WatchingNowEpisode> Function(
    String accountId,
    String categoryId,
    String seriesId,
  )
  cachedEpisodes;
  final List<WatchingNowEpisode>? Function(
    String accountId,
    String categoryId,
    String seriesId,
  )
  snapshotEpisodes;
  final bool Function(
    String accountId,
    String categoryId,
    String seriesId,
    WatchingNowEpisode episode,
  )
  isWatched;

  WatchingNowEpisodesResponse handle(String requestTarget) {
    final query = Uri.parse(requestTarget).queryParameters;
    final accountId = query['accountId'] ?? '';
    final categoryId = query['categoryId'] ?? '';
    final seriesId = query['seriesId'] ?? '';
    if (seriesId.trim().isEmpty) {
      return (statusCode: 200, body: '[]');
    }

    var episodes = cachedEpisodes(accountId, categoryId, seriesId);
    if (episodes.isEmpty) {
      episodes = snapshotEpisodes(accountId, categoryId, seriesId) ?? const [];
    }
    return (
      statusCode: 200,
      body: jsonEncode([
        for (final episode in episodes)
          {
            'channelId': episode.channelId,
            'name': episode.name,
            'cmd': episode.command,
            'season': episode.season,
            'episodeNum': episode.episodeNumber,
            'watched': isWatched(accountId, categoryId, seriesId, episode)
                ? '1'
                : '0',
          },
      ]),
    );
  }
}
