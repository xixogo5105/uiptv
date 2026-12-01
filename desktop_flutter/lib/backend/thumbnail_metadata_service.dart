import 'imdb_metadata_cache.dart';
import 'imdb_metadata_lookup_service.dart';

class ThumbnailMetadataService {
  ThumbnailMetadataService({
    required this.isThumbnailModeEnabled,
    String Function(String url)? getMetadata,
    String Function()? languageTag,
    String Function()? tmdbBearerToken,
    ImdbMetadataCache? cache,
  }) : _languageTag = languageTag ?? _defaultLanguage,
       _tmdbBearerToken = tmdbBearerToken ?? _emptyToken,
       _lookup = ImdbMetadataLookupService(
         get: getMetadata ?? _emptyResponse,
         cache: cache,
       );

  final bool Function() isThumbnailModeEnabled;
  final String Function() _languageTag;
  final String Function() _tmdbBearerToken;
  final ImdbMetadataLookupService _lookup;

  Map<String, Object?> findBestEffortDetails(String title, String year) =>
      findBestEffortDetailsWithHints(title, year, const []);

  Map<String, Object?> findBestEffortDetailsWithHints(
    String title,
    String year,
    List<String> hints,
  ) => _lookup.findBestEffortDetails(
    title,
    '',
    fuzzyHints: _withYear(year, hints),
    thumbnailsEnabled: _thumbnailsEnabled,
    languageTag: _languageTag(),
    tmdbBearerToken: _tmdbBearerToken(),
  );

  Map<String, Object?> findBestEffortMovieDetails(String title, String year) =>
      findBestEffortMovieDetailsWithHints(title, year, const []);

  Map<String, Object?> findBestEffortMovieDetailsWithHints(
    String title,
    String year,
    List<String> hints,
  ) => _lookup.findBestEffortMovieDetails(
    title,
    '',
    fuzzyHints: _withYear(year, hints),
    thumbnailsEnabled: _thumbnailsEnabled,
    languageTag: _languageTag(),
    tmdbBearerToken: _tmdbBearerToken(),
  );

  void clearCache() => _lookup.clearCache();

  bool get _thumbnailsEnabled {
    try {
      return isThumbnailModeEnabled();
    } catch (_) {
      return false;
    }
  }

  List<String> _withYear(String year, List<String> hints) => [
    ...hints,
    if (year.trim().isNotEmpty) year,
  ];

  static String _emptyResponse(String url) => '';

  static String _defaultLanguage() => 'en-US';

  static String _emptyToken() => '';
}
