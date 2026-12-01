import 'provider_metadata.dart';

class StalkerChannel {
  const StalkerChannel({
    required this.id,
    required this.name,
    required this.categoryId,
    this.command = '',
    this.number = '',
    this.logo = '',
    this.extraJson = '{}',
  });

  final String id;
  final String name;
  final String categoryId;
  final String command;
  final String number;
  final String logo;
  final String extraJson;
}

class StalkerCategoryReloadResult {
  const StalkerCategoryReloadResult({
    required this.categoryTitles,
    required this.channels,
  });

  final List<String> categoryTitles;
  final List<StalkerChannel> channels;
}

class StalkerCacheSnapshot {
  const StalkerCacheSnapshot({
    required this.categoryTitles,
    required this.channels,
  });

  final List<String> categoryTitles;
  final List<StalkerChannel> channels;
}

typedef StalkerGenreRequest = Future<List<Map<String, Object?>>> Function();
typedef StalkerCategoryPageRequest = Future<Map<String, Object?>> Function({
  required String categoryId,
  required int page,
});

/// Loads every Stalker category page and only publishes a complete replacement.
class StalkerCategoryPageLoader {
  const StalkerCategoryPageLoader();

  Future<StalkerCategoryReloadResult> reload({
    required StalkerGenreRequest fetchGenres,
    required StalkerCategoryPageRequest fetchPage,
    required StalkerCacheSnapshot existing,
  }) async {
    final genres = await fetchGenres();
    final titles = <String>[];
    final channelsById = <String, StalkerChannel>{};

    for (final genre in genres) {
      final categoryId = _stringValue(genre['id']);
      final title = _stringValue(genre['title']);
      if (categoryId.isEmpty || title.isEmpty) continue;
      titles.add(title);

      Map<String, Object?>? firstPage;
      var expectedPages = 1;
      for (var page = 0; page < expectedPages; page++) {
        final response = await fetchPage(categoryId: categoryId, page: page);
        firstPage ??= response;
        if (page == 0) {
          final total = _intValue(response['total_items']);
          final pageSize = _intValue(response['max_page_items']);
          if (total > 0 && pageSize > 0) {
            expectedPages = (total / pageSize).ceil().clamp(1, 10000);
          }
        }

        final rawRows = response['data'];
        if (rawRows is! List) {
          if (page == 0) break;
          throw StateError('Invalid Stalker category page response');
        }
        if (rawRows.isEmpty) {
          if (page == 0 && expectedPages > 1) continue;
          break;
        }

        for (final rawRow in rawRows) {
          if (rawRow is! Map) throw StateError('Invalid Stalker channel row');
          final row = Map<String, Object?>.from(rawRow);
          var id = _stringValue(row['id']);
          if (id.isEmpty) continue;
          final numericId = int.tryParse(id);
          if (numericId != null && numericId == page) id = '${numericId + 1}';
          final name = _stringValue(row['name']);
          final rowCategory = _stringValue(row['tv_genre_id']);
          final channel = StalkerChannel(
            id: id,
            name: name,
            categoryId: rowCategory.isEmpty ? categoryId : rowCategory,
            command: _stringValue(row['cmd']),
            number: _stringValue(row['number']),
            logo: _stringValue(row['logo']).isNotEmpty
                ? _stringValue(row['logo'])
                : _stringValue(row['screenshot_uri']),
            extraJson: const ChannelExtraJsonCompactor().compactObject(row),
          );
          channelsById.putIfAbsent(id.toLowerCase(), () => channel);
        }
      }
      if (firstPage == null) continue;
    }

    return StalkerCategoryReloadResult(
      categoryTitles: List.unmodifiable(titles),
      channels: List.unmodifiable(channelsById.values),
    );
  }
}

String _stringValue(Object? value) => value?.toString().trim() ?? '';

int _intValue(Object? value) =>
    value is int ? value : int.tryParse(_stringValue(value)) ?? 0;
