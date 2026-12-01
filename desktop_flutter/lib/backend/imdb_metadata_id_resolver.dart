class ImdbMetadataIdResolver {
  const ImdbMetadataIdResolver._();

  static bool isLikelyImdbId(String? value) =>
      value != null && RegExp(r'^tt\d+$').hasMatch(value);

  static String resolvePreferredId({
    String? preferredId,
    String? candidateId,
    bool preferredIsConsistent = true,
  }) {
    final preferred = preferredId ?? '';
    final candidate = candidateId ?? '';
    if (isLikelyImdbId(preferred) && preferredIsConsistent) return preferred;
    if (isLikelyImdbId(candidate)) return candidate;
    return isLikelyImdbId(preferred) ? preferred : '';
  }

  static Map<String, Object?> initializeDetails(String? id) {
    if (!isLikelyImdbId(id)) return {};
    final normalized = id!;
    return {
      'tmdb': normalized,
      'imdbUrl': 'https://www.imdb.com/title/$normalized/',
    };
  }
}
