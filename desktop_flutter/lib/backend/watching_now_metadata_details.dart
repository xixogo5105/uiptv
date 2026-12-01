import 'playback_selection_store.dart';

typedef WatchingNowMetadataLookup = Map<String, Object?> Function(
  String title,
  String preferredImdbId,
);

class WatchingNowMetadataDetailsService {
  const WatchingNowMetadataDetailsService({
    this.playbackStore = const DesktopWatchingNowPlaybackStore(),
  });

  final DesktopWatchingNowPlaybackStore playbackStore;

  Map<String, Object?>? details(
    String playbackId, {
    required WatchingNowMetadataLookup lookup,
  }) {
    final selection = playbackStore.resolve(playbackId);
    if (selection == null || selection.mode != 'series') return null;
    final metadata = lookup(selection.seriesTitle, '');
    return {
      'name': _firstString(metadata['name'], selection.seriesTitle),
      'poster': _firstString(metadata['cover'], selection.seriesPoster),
      'plot': _string(metadata['plot']),
      'rating': _string(metadata['rating']),
      'genre': _string(metadata['genre']),
      'releaseDate': _string(metadata['releaseDate']),
      'episodesMeta': metadata['episodesMeta'] is List
          ? List.unmodifiable(metadata['episodesMeta'] as List)
          : const <Object?>[],
    };
  }

  String _firstString(Object? value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value : fallback;

  String _string(Object? value) => value?.toString() ?? '';
}
