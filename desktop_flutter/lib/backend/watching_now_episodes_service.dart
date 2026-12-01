import 'catalogue_models.dart';
import 'desktop_api_dtos.dart';
import 'playback_selection_store.dart';

class WatchingNowEpisodesService {
  const WatchingNowEpisodesService({
    this.playbackStore = const DesktopWatchingNowPlaybackStore(),
    this.dtos = const DesktopApiDtos(),
  });

  final DesktopWatchingNowPlaybackStore playbackStore;
  final DesktopApiDtos dtos;

  Map<String, Object?>? list({
    required String playbackId,
    required List<CatalogueChannel> episodes,
    required int offset,
    required int limit,
  }) {
    final series = playbackStore.resolve(playbackId);
    if (series == null || series.mode != 'series') return null;
    final start = offset < 0 ? 0 : offset;
    final boundedLimit = limit < 1 ? 1 : (limit > 200 ? 200 : limit);
    final page = start >= episodes.length
        ? const <CatalogueChannel>[]
        : episodes.skip(start).take(boundedLimit).toList();
    return {
      'items': [
        for (final episode in page)
          dtos.watchingEpisode(
            episode,
            playbackStore.registerEpisode(series, episode),
          ),
      ],
      'offset': start,
      'limit': boundedLimit,
      'nextOffset': start + page.length,
      'hasMore': start + page.length < episodes.length,
    };
  }
}
