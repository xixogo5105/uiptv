class JsonApiCategory {
  const JsonApiCategory({
    required this.dbId,
    required this.providerId,
    required this.accountId,
    required this.title,
    required this.mode,
  });

  final String dbId;
  final String providerId;
  final String accountId;
  final String title;
  final String mode;
}

class JsonApiChannel {
  const JsonApiChannel({
    required this.channelId,
    required this.name,
    required this.accountId,
    required this.categoryDbId,
    required this.categoryId,
    required this.mode,
    this.season = '',
    this.episodeNum = '',
  });

  final String channelId;
  final String name;
  final String accountId;
  final String categoryDbId;
  final String categoryId;
  final String mode;
  final String season;
  final String episodeNum;
}

class JsonApiWatchState {
  const JsonApiWatchState({
    required this.accountId,
    required this.categoryId,
    required this.seriesId,
    required this.episodeId,
    required this.season,
  });

  final String accountId;
  final String categoryId;
  final String seriesId;
  final String episodeId;
  final String season;
}

class HttpJsonResponse {
  const HttpJsonResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Object body;
}

/// Contract for the core catalogue JSON responses served by the Java backend.
class HttpJsonHandlers {
  const HttpJsonHandlers();

  HttpJsonResponse categoryServer({
    required String accountId,
    required List<JsonApiCategory> categories,
  }) {
    final scoped = categories
        .where((category) => category.accountId == accountId)
        .toList(growable: false);
    final allCategories = scoped
        .where((category) => _isAll(category.title))
        .toList(growable: false);
    final rows = <Map<String, Object?>>[];
    if (allCategories.isNotEmpty) {
      rows.addAll(allCategories.map(_categoryJson));
    } else {
      rows.add(_categoryJson(
        JsonApiCategory(
          dbId: 'all',
          providerId: 'all',
          accountId: accountId,
          title: 'All',
          mode: scoped.isEmpty ? 'live' : scoped.first.mode,
        ),
      ));
    }
    rows.addAll(scoped.where((category) => !_isAll(category.title)).map(_categoryJson));
    return _jsonResponse(rows);
  }

  HttpJsonResponse channelServer({
    required String accountId,
    required String categoryId,
    required String mode,
    required List<JsonApiCategory> categories,
    required List<JsonApiChannel> channels,
    required List<JsonApiWatchState> watchStates,
  }) {
    final scopedCategories = categories
        .where((category) =>
            category.accountId == accountId &&
            category.mode.toLowerCase() == mode.toLowerCase())
        .toList(growable: false);
    final allRequested = _isAll(categoryId);
    final allRows = scopedCategories.where((category) => _isAll(category.title));
    var selectedCategories = allRequested
        ? scopedCategories.where((category) => !_isAll(category.title)).toList()
        : scopedCategories
              .where((category) =>
                  category.dbId == categoryId ||
                  category.providerId == categoryId)
              .toList();
    if (allRequested && selectedCategories.isEmpty) {
      selectedCategories = allRows.toList();
    }
    final selectedDbIds = selectedCategories.map((category) => category.dbId).toSet();
    final selectedProviderIds =
        selectedCategories.map((category) => category.providerId).toSet();
    final selectedChannels = channels.where((channel) {
      if (channel.accountId != accountId ||
          channel.mode.toLowerCase() != mode.toLowerCase()) {
        return false;
      }
      if (allRequested && selectedCategories.isEmpty) return true;
      return selectedDbIds.contains(channel.categoryDbId) ||
          selectedProviderIds.contains(channel.categoryId);
    });
    final rows = selectedChannels
        .map((channel) => _channelJson(
              channel,
              watched: mode.toLowerCase() == 'series' &&
                  watchStates.any((state) =>
                      state.accountId == accountId &&
                      selectedProviderIds.contains(state.categoryId) &&
                      state.seriesId == channel.channelId &&
                      state.episodeId.trim().isNotEmpty),
            ))
        .toList(growable: false);
    return _jsonResponse(rows);
  }

  HttpJsonResponse webChannelServer({
    required String accountId,
    required String categoryId,
    required int page,
    required int pageSize,
    required List<JsonApiCategory> categories,
    required List<JsonApiChannel> channels,
  }) {
    final selected = channels.where((channel) {
      if (channel.accountId != accountId) return false;
      if (_isAll(categoryId)) {
        final regularCategories = categories
            .where((category) =>
                category.accountId == accountId && !_isAll(category.title))
            .toList(growable: false);
        if (regularCategories.isEmpty) {
          return categories.any((category) =>
                  category.accountId == accountId &&
                  _isAll(category.title) &&
                  category.dbId == channel.categoryDbId) ||
              _isAll(channel.categoryId);
        }
        return regularCategories.any((category) =>
            category.dbId == channel.categoryDbId ||
            category.providerId == channel.categoryId);
      }
      return categories.any((category) =>
              category.accountId == accountId &&
              (category.dbId == categoryId ||
                  category.providerId == categoryId) &&
              (category.dbId == channel.categoryDbId ||
                  category.providerId == channel.categoryId));
    }).toList(growable: false);
    final safePageSize = pageSize > 0 ? pageSize : 120;
    final start = page <= 0 ? 0 : (page - 1) * safePageSize;
    final end = (start + safePageSize).clamp(0, selected.length);
    final items = start >= selected.length
        ? <Map<String, Object?>>[]
        : selected
              .sublist(start, end)
              .map(_channelJson)
              .toList(growable: false);
    final hasMore = end < selected.length;
    return _jsonResponse({
      'items': items,
      'nextPage': hasMore ? page + 1 : page,
      'hasMore': hasMore,
      'apiOffset': 0,
    });
  }

  HttpJsonResponse seriesEpisodesServer({
    required String accountId,
    required String seriesId,
    required String categoryId,
    required List<JsonApiChannel> episodes,
    required List<JsonApiWatchState> watchStates,
  }) {
    final matching = episodes.where((episode) =>
        episode.accountId == accountId &&
        (episode.categoryDbId == categoryId ||
            episode.categoryId == categoryId));
    final rows = matching
        .map((episode) => _channelJson(
              episode,
              watched: watchStates.any((state) =>
                  state.accountId == accountId &&
                  state.categoryId == categoryId &&
                  state.seriesId == seriesId &&
                  state.episodeId == episode.channelId &&
                  state.season == episode.season),
            ))
        .toList(growable: false);
    return _jsonResponse(rows);
  }

  HttpJsonResponse _jsonResponse(Object body) => HttpJsonResponse(
    statusCode: 200,
    headers: const {'Content-Type': 'application/json; charset=UTF-8'},
    body: body,
  );

  Map<String, Object?> _categoryJson(JsonApiCategory category) => {
    'dbId': category.dbId,
    'categoryId': category.providerId,
    'accountId': category.accountId,
    'title': category.title,
  };

  Map<String, Object?> _channelJson(
    JsonApiChannel channel, {
    bool watched = false,
  }) => {
    'channelId': channel.channelId,
    'name': channel.name,
    'categoryId': channel.categoryId,
    'season': channel.season,
    'episodeNum': channel.episodeNum,
    'watched': watched,
  };

  bool _isAll(String value) => value.trim().toLowerCase() == 'all';
}
