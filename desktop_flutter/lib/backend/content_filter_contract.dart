import 'dart:convert';

class ContentFilterSettings {
  const ContentFilterSettings({required this.categoryFilter, required this.channelFilter, required this.pauseFiltering});
  final String categoryFilter;
  final String channelFilter;
  final bool pauseFiltering;
}

class FilteredChannel {
  const FilteredChannel({required this.id, required this.name, required this.censored});
  final String id;
  final String name;
  final bool censored;
}

class FilteredCategory {
  const FilteredCategory({required this.id, required this.title, required this.censored});
  final String id;
  final String title;
  final bool censored;
}

class StreamedVodFilterResult {
  const StreamedVodFilterResult({required this.visibleChannels, required this.renderedBatches, required this.cachedChannelCount});
  final List<FilteredChannel> visibleChannels;
  final List<List<FilteredChannel>> renderedBatches;
  final int cachedChannelCount;
}

class ContentFilterContract {
  const ContentFilterContract();

  List<FilteredChannel> parseItvChannels(String json, {required ContentFilterSettings settings, required bool censor}) =>
      _parseRows(json, const ['js', 'data'], (row) => FilteredChannel(
        id: (row['id'] ?? '').toString(),
        name: (row['name'] ?? '').toString(),
        censored: _isCensored(row['censored']),
      )).where((channel) =>
          !censor ||
          settings.pauseFiltering ||
          !_matches(channel.name, settings.channelFilter)).toList();

  List<FilteredCategory> parseCategories(String json, {required ContentFilterSettings settings, required bool censor}) =>
      _parseRows(json, const ['js'], (row) => FilteredCategory(
        id: (row['id'] ?? '').toString(),
        title: (row['title'] ?? '').toString(),
        censored: _isCensored(row['censored']),
      )).where((category) =>
          !censor ||
          settings.pauseFiltering ||
          !_matches(category.title, settings.categoryFilter)).toList();

  StreamedVodFilterResult streamXtremeVod({required String categoryFilter, required List<FilteredChannel> providerChannels}) =>
      StreamedVodFilterResult(
        visibleChannels: providerChannels
            .where((channel) => !_matches(channel.name, categoryFilter))
            .toList(growable: false),
        renderedBatches: [
          providerChannels
              .where((channel) => !_matches(channel.name, categoryFilter))
              .toList(growable: false),
        ],
        cachedChannelCount: providerChannels.length,
      );
}

List<T> _parseRows<T>(String source, List<String> path, T Function(Map<String, dynamic>) parse) {
  try {
    Object? decoded = jsonDecode(source);
    for (final key in path) {
      if (decoded is Map) decoded = decoded[key];
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((row) => parse(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  } on FormatException {
    return const [];
  } on TypeError {
    return const [];
  }
}

bool _matches(String value, String csv) {
  final normalized = value.toLowerCase();
  return csv
      .split(',')
      .map((term) => term.trim().toLowerCase())
      .where((term) => term.isNotEmpty)
      .any(normalized.contains);
}

bool _isCensored(Object? value) => switch (value) {
  bool boolean => boolean,
  num number => number != 0,
  String text => text.trim() == '1' || text.trim().toLowerCase() == 'true',
  _ => false,
};
