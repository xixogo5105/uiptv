import 'm3u_cache_reload_engine.dart';

class M3uCacheReloaderCoverageContract {
  const M3uCacheReloaderCoverageContract();

  Map<String, Object?> skipsPersistenceForEmptyCategories() {
    final result = _reload(categories: const [], channels: const {});
    return {
      'cachedCategoriesEmpty': result.savedCategoryTitles.isEmpty,
      'logsNoCategories': result.logs.any(
        (message) => message.contains('No categories found'),
      ),
    };
  }

  Map<String, Object?> persistsSuccessfulCategoriesAndIgnoresFailures() {
    final result = _reload(
      categories: const ['News', 'Sports'],
      channels: {
        'News': [_channel('news-1', 'News One')],
      },
      failedCategories: const {'Sports'},
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'savedChannelCount': result.savedChannelCount,
      'logsSuccessfulSave': result.logs.any(
        (message) => message.contains('saved Successfully'),
      ),
      'logsFilteredSports': result.logs.any(
        (message) => message.contains('Filtering out empty category: Sports'),
      ),
    };
  }

  Map<String, Object?> buildsChannelMapOnce() {
    final result = _reload(
      categories: const ['All', 'News', 'Sports'],
      channels: {
        'All': [_channel('all-1', 'All One'), _channel('all-2', 'All Two')],
        'News': [_channel('news-1', 'News One')],
        'Sports': [_channel('sports-1', 'Sports One')],
      },
    );
    return {
      'channelMapBuildCount': result.channelMapBuildCount,
      'savedCategoryCount': result.savedCategoryTitles.length,
    };
  }

  Map<String, Object?> treatsOneNonAllCategoryAsAll() {
    final result = _reload(
      categories: const ['All', 'Movies'],
      channels: {
        'Movies': [_channel('movie-1', 'Movie One'), _channel('movie-2', 'Movie Two')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'savedCategoryTitle': result.savedCategoryTitles.first,
      'savedChannelCount': result.savedChannelCount,
      'logsSingleCategoryNormalization': result.logs.any(
        (message) => message.contains('Single non-All category detected'),
      ),
    };
  }

  Map<String, Object?> createsUncategorizedOnlyWhenPopulated() {
    final result = _reload(
      categories: const ['All', 'Sports', 'Uncategorized'],
      channels: {
        'All': [_channel('all-1', 'All One')],
        'Sports': [_channel('sports-1', 'Sports One')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'hasAll': result.savedCategoryTitles.contains('All'),
      'hasSports': result.savedCategoryTitles.contains('Sports'),
      'hasUncategorized': result.savedCategoryTitles.contains('Uncategorized'),
    };
  }

  Map<String, Object?> retainsPopulatedUncategorizedAlongsideOtherCategories() {
    final result = _reload(
      categories: const ['All', 'Sports', 'Uncategorized'],
      channels: {
        'All': [_channel('all-1', 'All One')],
        'Sports': [_channel('sports-1', 'Sports One')],
        'Uncategorized': [_channel('uncat-1', 'No Group')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'hasUncategorized': result.savedCategoryTitles.contains('Uncategorized'),
    };
  }

  Map<String, Object?> avoidsUncategorizedForAllOnly() {
    final result = _reload(
      categories: const ['All'],
      channels: {
        'All': [_channel('all-1', 'Channel One'), _channel('all-2', 'Channel Two')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'savedCategoryTitle': result.savedCategoryTitles.first,
      'hasUncategorized': result.savedCategoryTitles.contains('Uncategorized'),
    };
  }

  Map<String, Object?> preservesMultipleCategories() {
    final result = _reload(
      categories: const ['All', 'News', 'Sports'],
      channels: {
        'All': [_channel('all-1', 'All One')],
        'News': [_channel('news-1', 'News One')],
        'Sports': [_channel('sports-1', 'Sports One')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'hasAll': result.savedCategoryTitles.contains('All'),
      'hasNews': result.savedCategoryTitles.contains('News'),
      'hasSports': result.savedCategoryTitles.contains('Sports'),
    };
  }

  Map<String, Object?> appliesFiltersBeforePersisting() {
    final result = _reload(
      categories: const ['All', 'Adult', 'Sports', 'News', 'Premium'],
      channels: {
        'All': [
          _channel('adult-1', 'Adult One'),
          _channel('sports-1', 'Sports One'),
          _channel('news-1', 'News One'),
          _channel('premium-1', 'Premium One'),
        ],
        'Adult': [_channel('adult-1', 'Adult One')],
        'Sports': [_channel('sports-1', 'Sports One')],
        'News': [_channel('news-1', 'News One')],
        'Premium': [_channel('premium-1', 'Premium One')],
      },
      hiddenCategories: const {'Adult'},
      hiddenChannelFragments: const {'Premium'},
    );
    final savedNames = result.savedChannelNamesByCategory.values
        .expand((names) => names)
        .toSet();
    return {
      'savedCategoryTitles': result.savedCategoryTitles,
      'blockedChannelIdsMissing':
          !savedNames.contains('Adult One') && !savedNames.contains('Premium One'),
      'channelCount': result.savedChannelCount,
      'censoredCategoryLog': result.logs.firstWhere(
        (message) => message.startsWith('Censored Categories'),
        orElse: () => '',
      ),
      'censoredChannelLog': result.logs.firstWhere(
        (message) => message.startsWith('Censored Channels'),
        orElse: () => '',
      ),
    };
  }

  Map<String, Object?> removesEmptyCategories() {
    final result = _reload(
      categories: const ['All', 'News', 'Sports'],
      channels: {
        'All': [_channel('all-1', 'All One')],
        'Sports': [_channel('sports-1', 'Sports One')],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'hasAll': result.savedCategoryTitles.contains('All'),
      'hasSports': result.savedCategoryTitles.contains('Sports'),
      'hasNews': result.savedCategoryTitles.contains('News'),
      'logsFilteredNews': result.logs.any(
        (message) => message.contains('Filtering out empty category: News'),
      ),
    };
  }

  Map<String, Object?> mergesUndefinedGroupIntoAll() {
    final result = _reload(
      categories: const ['All', 'Undefined'],
      channels: {
        'Undefined': [
          _channel('ftf-1', 'FTF Sports'),
          _channel('horizon-1', 'Horizon Sports'),
          _channel('boat-1', 'The Boat Show'),
        ],
      },
    );
    return {
      'savedCategoryCount': result.savedCategoryTitles.length,
      'savedCategoryTitle': result.savedCategoryTitles.first,
      'savedChannelCount': result.savedChannelCount,
      'logsSingleCategoryNormalization': result.logs.any(
        (message) => message.contains('Single non-All category detected'),
      ),
    };
  }

  Map<String, Object?> emptyCategoriesWithNoChannelsSaveNothing() {
    final result = _reload(categories: const [], channels: const {});
    return {'savedCategoryCount': result.savedCategoryTitles.length};
  }

  M3uCacheReloadReport _reload({
    required List<String> categories,
    required Map<String, List<M3uCacheReloadChannel>> channels,
    Set<String> hiddenCategories = const {},
    Set<String> hiddenChannelFragments = const {},
    Set<String> failedCategories = const {},
  }) =>
      const M3uCacheReloadEngine().reload(
        categoryTitles: categories,
        loadChannelsByCategory: (_) => channels,
        hiddenCategories: hiddenCategories,
        hiddenChannelNameFragments: hiddenChannelFragments,
        failedChannelCategories: failedCategories,
      );

  M3uCacheReloadChannel _channel(String id, String name) =>
      M3uCacheReloadChannel(id: id, name: name);
}
