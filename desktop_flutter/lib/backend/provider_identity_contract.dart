enum ProviderCatalogMode { live, vod, series }

class ProviderIdentityAccount {
  const ProviderIdentityAccount({required this.dbId, required this.type});

  final String dbId;
  final String type;
}

class ProviderIdentityCategory {
  const ProviderIdentityCategory({
    required this.dbId,
    required this.providerId,
    required this.accountDbId,
  });

  final String dbId;
  final String providerId;
  final String accountDbId;
}

class ProviderIdentityChannel {
  const ProviderIdentityChannel({
    required this.dbId,
    required this.providerId,
    required this.categoryDbId,
    required this.accountDbId,
    required this.name,
  });

  final String dbId;
  final String providerId;
  final String categoryDbId;
  final String accountDbId;
  final String name;
}

typedef ProviderIdentityFindAccount = ProviderIdentityAccount? Function(
  String accountDbId,
);
typedef ProviderIdentityFindCategory = ProviderIdentityCategory? Function(
  ProviderIdentityAccount account,
  ProviderCatalogMode mode,
  String categoryDbId,
);
typedef ProviderIdentityLoadChannels = List<ProviderIdentityChannel> Function(
  ProviderIdentityAccount account,
  String providerCategoryId,
  String localCategoryDbId,
);
typedef ProviderIdentityFindChannel = ProviderIdentityChannel? Function(
  ProviderIdentityAccount account,
  String categoryDbId,
  String channelDbId,
);
typedef ProviderIdentityPlayer = String? Function(
  ProviderIdentityAccount account,
  ProviderIdentityChannel channel,
  String episodeId,
  String seriesId,
  String providerCategoryId,
);

/// Test-first contract for translating local row keys to provider identifiers.
class ProviderIdentityContract {
  const ProviderIdentityContract({
    required this.findAccount,
    required this.findCategory,
    required this.loadChannels,
    required this.findChannel,
    required this.play,
  });

  final ProviderIdentityFindAccount findAccount;
  final ProviderIdentityFindCategory findCategory;
  final ProviderIdentityLoadChannels loadChannels;
  final ProviderIdentityFindChannel findChannel;
  final ProviderIdentityPlayer play;

  List<ProviderIdentityChannel> listChannels({
    required String accountDbId,
    required ProviderCatalogMode mode,
    required String categoryDbId,
  }) {
    final account = findAccount(accountDbId);
    if (account == null) return const [];
    if (_isAll(categoryDbId)) {
      return loadChannels(account, '', categoryDbId);
    }
    final category = findCategory(account, mode, categoryDbId);
    if (category == null || category.accountDbId != account.dbId) {
      return const [];
    }
    return loadChannels(account, category.providerId, categoryDbId);
  }

  List<ProviderIdentityChannel> listStalkerWebChannels({
    required String accountDbId,
    required ProviderCatalogMode mode,
    required String categoryDbId,
    required List<ProviderIdentityChannel> Function(
      ProviderIdentityAccount account,
      Map<String, String> parameters,
    )
    fetch,
  }) {
    final account = findAccount(accountDbId);
    if (account == null || account.type != 'STALKER_PORTAL') return const [];
    final providerCategoryId = _providerCategoryId(
      account,
      mode,
      categoryDbId,
    );
    if (providerCategoryId == null) return const [];
    final series = mode == ProviderCatalogMode.series;
    final parameters = <String, String>{
      'type': mode.name == 'live' ? 'itv' : mode.name,
      'action': 'get_ordered_list',
      'genre': providerCategoryId,
      'force_ch_link_check': '',
      'fav': '0',
      'sortby': 'added',
      'hd': '1',
      'p': '0',
      'per_page': '999',
      'max_count': '0',
      'JsHttpRequest': '${DateTime.now().millisecondsSinceEpoch}-xml',
    };
    if (series) {
      parameters.addAll({
        'movie_id': '0',
        'category': providerCategoryId,
        'season_id': '0',
        'episode_id': '0',
      });
    }
    return fetch(account, parameters);
  }

  String? resolveDirectPlayback({
    required String accountDbId,
    required String categoryDbId,
    required String channelDbId,
    required String action,
    String episodeId = '',
    String seriesId = '',
  }) {
    final account = findAccount(accountDbId);
    if (account == null) return null;
    final mode = switch (action.toLowerCase()) {
      'vod' => ProviderCatalogMode.vod,
      'series' => ProviderCatalogMode.series,
      _ => ProviderCatalogMode.live,
    };
    final category = _isAll(categoryDbId)
        ? null
        : findCategory(account, mode, categoryDbId);
    if (!_isAll(categoryDbId) &&
        (category == null || category.accountDbId != account.dbId)) {
      return null;
    }

    // Use local row IDs only for repository lookups. Player calls receive the
    // resolved channel, whose providerId is kept intact by the channel model.
    final channel = findChannel(account, categoryDbId, channelDbId);
    if (channel == null || channel.accountDbId != account.dbId) return null;
    final providerCategoryId = mode == ProviderCatalogMode.series
        ? category?.providerId ?? ''
        : '';
    return play(
      account,
      channel,
      episodeId,
      seriesId,
      providerCategoryId,
    );
  }

  String? _providerCategoryId(
    ProviderIdentityAccount account,
    ProviderCatalogMode mode,
    String categoryDbId,
  ) {
    if (_isAll(categoryDbId)) return '';
    final category = findCategory(account, mode, categoryDbId);
    if (category == null || category.accountDbId != account.dbId) return null;
    return category.providerId;
  }

  bool _isAll(String categoryDbId) =>
      categoryDbId.trim().toLowerCase() == 'all';
}
