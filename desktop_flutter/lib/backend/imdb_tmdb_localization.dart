import 'imdb_metadata_json_mappers.dart';
import 'imdb_metadata_request_utils.dart';
import 'imdb_tvmaze_episode_index.dart';

/// Applies localized TMDB fields and season episode enrichment to metadata.
class ImdbTmdbLocalization {
  const ImdbTmdbLocalization._();

  static void apply({
    required Map<String, Object?> details,
    required Map<String, Object?> primaryMeta,
    required Map<String, Object?> secondaryMeta,
    required bool moviePreferred,
    required String languageTag,
    required String bearerToken,
    required ImdbMetadataRawGet send,
  }) {
    if (languageTag.trim().isEmpty) return;
    final tmdbId = ImdbMetadataRequestUtils.resolveTmdbMediaId(
      primaryMeta,
      secondaryMeta,
    );
    if (tmdbId.isEmpty) return;

    if (!languageTag.toLowerCase().startsWith('en')) {
      final primaryType = moviePreferred ? 'movie' : 'tv';
      final secondaryType = moviePreferred ? 'tv' : 'movie';
      final primary = ImdbMetadataRequestUtils.fetchLocalizedDetails(
        tmdbId: tmdbId,
        mediaType: primaryType,
        bearerToken: bearerToken,
        languageTag: languageTag,
        send: send,
      );
      final secondary = ImdbMetadataRequestUtils.fetchLocalizedDetails(
        tmdbId: tmdbId,
        mediaType: secondaryType,
        bearerToken: bearerToken,
        languageTag: languageTag,
        send: send,
      );
      final selected = primary.isNotEmpty ? primary : secondary;
      if (selected.isNotEmpty) {
        final localized = <String, Object?>{};
        ImdbMetadataJsonMappers.populateTmdbLocalizedDetails(
          localized,
          selected,
        );
        ImdbMetadataJsonMappers.applyLocalizedTmdbFields(details, localized);
      }
    }

    if (moviePreferred) return;
    final rawEpisodes = details['episodesMeta'];
    if (rawEpisodes is! List) return;
    final episodeRows = rawEpisodes
        .whereType<Map>()
        .map((row) => Map<String, Object?>.from(row))
        .toList();
    final bySeasonEpisode = ImdbTvmazeEpisodeIndex.indexBySeasonEpisode(
      episodeRows,
    );
    final seasons = ImdbMetadataRequestUtils.collectTmdbSeasons(
      bySeasonEpisode.keys,
    );
    for (final season in seasons) {
      final localizedEpisodes = ImdbMetadataRequestUtils.fetchSeasonEpisodes(
        tmdbId: tmdbId,
        season: season,
        bearerToken: bearerToken,
        languageTag: languageTag,
        send: send,
      );
      for (final episode in localizedEpisodes) {
        ImdbMetadataJsonMappers.mergeLocalizedEpisode(
          bySeasonEpisode,
          season,
          episode,
        );
      }
    }
    details['episodesMeta'] = episodeRows;
  }
}
