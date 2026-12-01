import 'xtreme_cache_reload_control_flow.dart';
import 'xtreme_cache_reload_engine.dart';

class XtremeApiCacheReloadContract {
  const XtremeApiCacheReloadContract();

  static const _engine = XtremeCacheReloadEngine();
  static const _credentials = [
    XtremeReloadCredential(username: 'primary', password: 'secret'),
  ];

  Map<String, Object?> categoryOnlyRefreshWithFallback(int count) {
    final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
    final categories = [
      for (var i = 1; i <= count; i++)
        XtremeReloadCategoryData(id: '$i', title: 'Category $i'),
    ];
    var bulkRequests = 0;
    var categoryRequests = 0;
    final result = _engine.reload(
      account: account,
      credentials: _credentials,
      fetchCategories: (a, _) =>
          a.action == XtremeReloadAction.itv ? categories : const [],
      fetchGlobalChannels: (_, _) {
        bulkRequests++;
        throw StateError('bulk unavailable');
      },
      fetchCategoryChannels: (id, _, _) {
        categoryRequests++;
        return [
          XtremeReloadChannelData(
            id: 'stream-$id', categoryId: id, name: 'Channel $id', command: id,
          ),
        ];
      },
      save: (_) {},
    );
    return {
      'categoryCount': result.categoriesByAction[XtremeReloadAction.itv]!.length,
      'cachedChannelCount': result.channelCount,
      'bulkFetchFailedThenCategoryFetchUsed':
          bulkRequests == 1 && categoryRequests == count,
    };
  }

  Map<String, Object?> failedCategoryKeepsOldCache() {
    final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
    const old = XtremeReloadSnapshot(
      categoriesByAction: {
        XtremeReloadAction.itv: [
          XtremeReloadCategoryData(id: 'old', title: 'Existing'),
        ],
      },
      channelsByCategory: {
        'old': [
          XtremeReloadChannelData(
            id: 'old-stream', categoryId: 'old', name: 'Existing', command: 'old',
          ),
        ],
      },
    );
    var persisted = old;
    var threw = false;
    try {
      _engine.reload(
        account: account,
        credentials: _credentials,
        fetchCategories: (_, _) => const [
          XtremeReloadCategoryData(id: '1', title: 'One'),
          XtremeReloadCategoryData(id: '2', title: 'Two'),
        ],
        fetchGlobalChannels: (_, _) => const [],
        fetchCategoryChannels: (id, _, _) {
          if (id == '2') throw StateError('request failed');
          return const [
            XtremeReloadChannelData(
              id: 'new', categoryId: '1', name: 'New', command: 'new',
            ),
          ];
        },
        save: (snapshot) => persisted = snapshot,
      );
    } on StateError {
      threw = true;
    }
    return {
      'throwsIllegalState': threw,
      'categoryTitle': persisted.categoriesByAction[XtremeReloadAction.itv]!.single.title,
      'channelCount': persisted.channelCount,
    };
  }

  Map<String, Object?> triesGroupedCredentials() {
    const credentials = [
      XtremeReloadCredential(username: 'first', password: 'pass1'),
      XtremeReloadCredential(username: 'second', password: 'pass2'),
    ];
    final result = _engine.reload(
      account: XtremeReloadAccount(action: XtremeReloadAction.itv),
      credentials: credentials,
      fetchCategories: (_, _) => const [
        XtremeReloadCategoryData(id: '10', title: 'News'),
      ],
      fetchGlobalChannels: (_, credential) => [
        XtremeReloadChannelData(
          id: credential.username,
          categoryId: '10',
          name: credential.username,
          command: credential.username,
        ),
      ],
      fetchCategoryChannels: (_, _, _) => const [],
      save: (_) {},
    );
    return {'cachedChannelCount': result.channelCount};
  }

  Map<String, Object?> persistsVodCategoriesOnly() {
    final result = _engine.reload(
      account: XtremeReloadAccount(action: XtremeReloadAction.vod),
      credentials: _credentials,
      fetchCategories: (account, _) => account.action == XtremeReloadAction.vod
          ? const [XtremeReloadCategoryData(id: 'vod-1', title: 'Movies')]
          : const [],
      fetchGlobalChannels: (_, _) => throw StateError('unexpected global lookup'),
      fetchCategoryChannels: (_, _, _) =>
          throw StateError('unexpected category lookup'),
      save: (_) {},
    );
    return {
      'vodCategoryCount': result.categoriesByAction[XtremeReloadAction.vod]!.length,
      'liveCategoriesEmpty':
          result.categoriesByAction[XtremeReloadAction.itv]?.isEmpty ?? true,
    };
  }

  Map<String, Object?> globalLookupCachesAllModes() {
    final result = _engine.reload(
      account: XtremeReloadAccount(action: XtremeReloadAction.itv),
      credentials: _credentials,
      fetchCategories: (account, _) => switch (account.action) {
        XtremeReloadAction.itv => const [
            XtremeReloadCategoryData(id: '10', title: 'News'),
            XtremeReloadCategoryData(id: '20', title: 'Sports'),
          ],
        XtremeReloadAction.vod => const [
            XtremeReloadCategoryData(id: 'vod-1', title: 'Movies'),
          ],
        XtremeReloadAction.series => const [
            XtremeReloadCategoryData(id: 'series-1', title: 'Shows'),
          ],
      },
      fetchGlobalChannels: (_, _) => const [
        XtremeReloadChannelData(id: 'c1', categoryId: '10', name: 'News One', command: 'news'),
        XtremeReloadChannelData(id: 'c2', categoryId: '20', name: 'Sports One', command: 'sports'),
        XtremeReloadChannelData(id: 'c3', categoryId: '999', name: 'Orphan', command: 'orphan'),
      ],
      fetchCategoryChannels: (_, _, _) => const [],
      save: (_) {},
    );
    return {
      'liveCategoryCountIncludingOrphan': result.categoriesByAction[XtremeReloadAction.itv]!.length,
      'liveChannelCount': result.channelCount,
      'vodCategoryCount': result.categoriesByAction[XtremeReloadAction.vod]!.length,
      'seriesCategoryCount': result.categoriesByAction[XtremeReloadAction.series]!.length,
    };
  }

  Map<String, Object?> keepsBulkUncategorizedRows() {
    var perCategoryRequests = 0;
    final result = _engine.reload(
      account: XtremeReloadAccount(action: XtremeReloadAction.itv),
      credentials: _credentials,
      fetchCategories: (account, _) => account.action == XtremeReloadAction.itv
          ? const [
              XtremeReloadCategoryData(id: '10', title: 'News'),
              XtremeReloadCategoryData(id: '20', title: 'Sports'),
            ]
          : const [],
      fetchGlobalChannels: (_, _) => const [
        XtremeReloadChannelData(
          id: 'uncat', categoryId: '', name: 'Loose channel', command: 'loose',
        ),
      ],
      fetchCategoryChannels: (_, _, _) {
        perCategoryRequests++;
        return const [];
      },
      save: (_) {},
    );
    return {
      'categoryCountIncludingOrphan': result.categoriesByAction[XtremeReloadAction.itv]!.length,
      'channelCount': result.channelCount,
      'perCategoryFetchCount': perCategoryRequests,
    };
  }
}
