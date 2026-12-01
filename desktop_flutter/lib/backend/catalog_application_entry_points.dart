typedef CatalogAccountLookup<TAccount> = TAccount? Function(String accountId);

class CatalogPagedItems<TItem> {
  const CatalogPagedItems({
    required this.items,
    required this.nextPage,
    required this.hasMore,
    required this.apiOffset,
  });

  final List<TItem> items;
  final int nextPage;
  final bool hasMore;
  final int apiOffset;

  const CatalogPagedItems.empty()
    : items = const [],
      nextPage = 0,
      hasMore = false,
      apiOffset = 0;
}

class CatalogVodDetailsData {
  const CatalogVodDetailsData({required this.name});

  final String name;

  const CatalogVodDetailsData.fallback() : name = 'VOD';
}

class CatalogSeriesDetailsData<TSeason, TEpisode> {
  const CatalogSeriesDetailsData({
    required this.seasonInfo,
    required this.episodes,
    required this.episodesMetadata,
  });

  final TSeason seasonInfo;
  final List<TEpisode> episodes;
  final List<Object?> episodesMetadata;
}

/// Null and unknown accounts produce the same empty catalogue results as the
/// Java application service, before any provider or repository callback runs.
class CatalogApplicationEntryPoints<TAccount> {
  const CatalogApplicationEntryPoints({required this.findAccount});

  final CatalogAccountLookup<TAccount> findAccount;

  TAccount? _account(String? accountId) {
    final id = accountId?.trim() ?? '';
    if (id.isEmpty) return null;
    return findAccount(id);
  }

  List<TItem> listCategories<TItem>({
    required String? accountId,
    required Object? mode,
    required List<TItem> Function(TAccount account, Object? mode) load,
  }) {
    final account = _account(accountId);
    return account == null ? const [] : List.unmodifiable(load(account, mode));
  }

  List<TItem> listChannels<TItem>({
    required Object? query,
    required String? accountId,
    required List<TItem> Function(TAccount account, Object query) load,
  }) {
    final account = query == null ? null : _account(accountId);
    return account == null
        ? const []
        : List.unmodifiable(load(account, query!));
  }

  List<TItem> listSeriesEpisodes<TItem>({
    required Object? query,
    required String? accountId,
    required bool Function(Object query) isValid,
    required List<TItem> Function(TAccount account, Object query) load,
  }) {
    if (query == null || !isValid(query)) return const [];
    final account = _account(accountId);
    return account == null ? const [] : List.unmodifiable(load(account, query));
  }

  CatalogPagedItems<TItem> listWebChannels<TItem>({
    required Object? query,
    required String? accountId,
    required CatalogPagedItems<TItem> Function(TAccount account, Object query)
    load,
  }) {
    final account = query == null ? null : _account(accountId);
    return account == null
        ? CatalogPagedItems<TItem>.empty()
        : load(account, query!);
  }

  CatalogVodDetailsData getVodDetails({
    required Object? query,
    required String? accountId,
    required CatalogVodDetailsData Function(TAccount account, Object query)
    load,
  }) {
    if (query == null) return const CatalogVodDetailsData.fallback();
    final account = _account(accountId);
    return account == null
        ? const CatalogVodDetailsData.fallback()
        : load(account, query);
  }

  CatalogSeriesDetailsData<TSeason, TEpisode> getSeriesDetails<
    TSeason,
    TEpisode
  >({
    required Object? query,
    required String? accountId,
    required TSeason emptySeasonInfo,
    required CatalogSeriesDetailsData<TSeason, TEpisode> Function(
      TAccount account,
      Object query,
    )
    load,
  }) {
    if (query == null) {
      return CatalogSeriesDetailsData(
        seasonInfo: emptySeasonInfo,
        episodes: const [],
        episodesMetadata: const [],
      );
    }
    final account = _account(accountId);
    return account == null
        ? CatalogSeriesDetailsData(
            seasonInfo: emptySeasonInfo,
            episodes: const [],
            episodesMetadata: const [],
          )
        : load(account, query);
  }
}
