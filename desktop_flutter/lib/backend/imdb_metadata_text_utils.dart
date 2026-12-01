
/// Text normalization and bounded query helpers shared by metadata lookups.
class ImdbMetadataTextUtils {
  const ImdbMetadataTextUtils._();

  static String normalizeTitle(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    return value
        .toLowerCase()
        .replaceAll(
          RegExp(r'\b(uhd|fhd|hd|sd|4k|8k)\b', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(series|movie|complete|collection|season\s*\d+|episode\s*\d+)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String sanitizeEpisodeTitle(String? title) {
    final value = title?.trim() ?? '';
    return isGenericEpisodeTitle(value) ? '' : value;
  }

  static bool isGenericEpisodeTitle(String? title) {
    if (title == null || title.trim().isEmpty) return true;
    final match = RegExp(
      r'^(episode\s+\d+|ep\.?\s+\d+|e\d+)',
      caseSensitive: false,
    ).firstMatch(title);
    if (match == null) return false;
    final remainder = title.substring(match.end);
    return remainder
        .split('')
        .every(
          (character) =>
              character == ' ' ||
              character == '\t' ||
              character == '\n' ||
              character == '\r' ||
              character == ':' ||
              character == '-',
        );
  }

  static List<String> buildSearchQueries(
    String? rawTitle, {
    List<String>? fuzzyHints,
    int maxQueries = 8,
    int maxQueryChars = 160,
  }) {
    final queries = <String>{};

    void add(String? candidate) {
      if (candidate == null || candidate.trim().length < 2) return;
      var value = candidate.trim();
      if (value.length > maxQueryChars) {
        value = value.substring(0, maxQueryChars).trim();
      }
      if (value.isNotEmpty && queries.length < maxQueries) queries.add(value);
    }

    final normalized = normalizeTitle(rawTitle);
    add(rawTitle);
    add(normalized);
    add(normalized.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), ' '));
    add(normalized.replaceAll(RegExp(r'\bseason\s*\d+\b'), ' '));
    for (final hint in fuzzyHints ?? const <String>[]) {
      final normalizedHint = normalizeTitle(hint);
      add(hint);
      add(normalizedHint);
      add(normalizedHint.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), ' '));
    }
    if (queries.isEmpty) add(rawTitle);
    return List.unmodifiable(queries.take(maxQueries));
  }

  static double titleSimilarity(String? first, String? second) {
    final a = normalizeTitle(first);
    final b = normalizeTitle(second);
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    final aTokens = a.split(' ').toSet();
    final bTokens = b.split(' ').toSet();
    final intersection = aTokens.intersection(bTokens).length;
    final union = aTokens.length + bTokens.length - intersection;
    return union == 0 ? 0 : intersection / union;
  }

  static String firstNonBlank(Iterable<String?>? values) {
    for (final value in values ?? const <String?>[]) {
      if (value != null && value.trim().isNotEmpty) return value;
    }
    return '';
  }
}
