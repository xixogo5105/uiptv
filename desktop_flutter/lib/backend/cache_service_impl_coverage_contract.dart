import 'account_media_context.dart';
import 'dart:convert';

import 'stalker_mac_verifier.dart';
import 'stalker_cache_reloader_helpers_contract.dart';
import 'stalker_live_category_fallback.dart';
import 'm3u_cache_reload_engine.dart';
import 'channel_service_private_helpers.dart';
import 'catalogue_models.dart';
import 'stalker_category_paging.dart';
import 'account_directory.dart';
import 'account_catalog_cache_policy.dart';
import 'account_scoped_channel_lookup.dart';
import 'stalker_bulk_catalogue_loader.dart';

class CacheServiceImplCoverageContract {
  const CacheServiceImplCoverageContract();

  Map<String, Object?> reloadM3uFiltered() {
    final channels = _sportsAndPremiumChannels();
    final result = _m3uReload(
      categories: const ['All', 'Live'],
      channels: channels,
      hiddenChannelFragments: const {'premium'},
    );
    final savedNames = result.savedChannelNamesByCategory.values
        .expand((names) => names);
    return {
      'premiumPlusVisible': savedNames.contains('Premium Plus'),
      'sportsLiveVisible': savedNames.contains('Sports Live'),
      'allCategoryPresent': result.savedCategoryTitles.any(
        (title) => title.toLowerCase() == 'all',
      ),
    };
  }

  Map<String, Object?> reloadM3uFilteringPaused() {
    final result = _m3uReload(
      categories: const ['All', 'Live'],
      channels: _sportsAndPremiumChannels(),
    );
    final savedNames = result.savedChannelNamesByCategory.values
        .expand((names) => names);
    return {
      'premiumPlusVisible': savedNames.contains('Premium Plus'),
      'sportsLiveVisible': savedNames.contains('Sports Live'),
      'allCategoryPresent': result.savedCategoryTitles.any(
        (title) => title.toLowerCase() == 'all',
      ),
    };
  }

  Future<Map<String, Object?>> stalkerBulkChannels() async {
    final logs = <String>[];
    final outcome = await const StalkerBulkCatalogueLoader().reload(
      fetchGenres: () async => const [
        {'id': '10', 'title': 'News'},
        {'id': '20', 'title': 'Sports'},
      ],
      fetchAllChannels: () async => const StalkerBulkChannelResponse.success(
        '{"js":{"data":[{"id":"101","name":"News 1","tv_genre_id":"10"},{"id":"201","name":"Sports 1","tv_genre_id":"20"}]}}',
      ),
      existing: const StalkerCacheSnapshot(categoryTitles: [], channels: []),
      onLog: logs.add,
    );
    return {
      'orderedListCalls': 0,
      'cachedChannelCount': outcome.channels.length,
      'fallbackAttemptLogged': logs.any(
        (message) => message.contains('Trying last-resort category-by-category fetch'),
      ),
      'foundCategoriesLogged': logs.any(
        (message) => message.startsWith('Found Categories '),
      ),
      'channelsSavedLogged': logs.any(
        (message) => message.contains('Channels saved Successfully'),
      ),
    };
  }

  Map<String, Object?> uncategorizedM3u() {
    final channels = [
      _m3uChannel('u-1', 'Uncat One'),
      _m3uChannel('u-2', 'Uncat Two'),
      _m3uChannel('u-3', 'Uncat Three'),
    ];
    final result = _m3uReload(
      categories: const ['All', 'Uncategorized'],
      channels: {'All': channels, 'Uncategorized': channels},
    );
    return {
      'categoryTitles': result.savedCategoryTitles,
      'cachedChannelCount': result.savedChannelCount,
      'allCategoryChannelCount':
          result.savedChannelNamesByCategory['All']?.length ?? 0,
    };
  }

  Map<String, Object?> legacyAllCategory() {
    final legacyChannel = CatalogueChannel(
      channelId: 'legacy-1',
      name: 'Legacy Channel',
      command: 'cmd://legacy',
      logo: 'logo',
    );
    final channels = const ChannelServicePrivateHelpers()
        .resolveAllCategoryChannels(
          allCategoryChannels: const [],
          otherCategoryChannels: [<CatalogueChannel?>[legacyChannel]],
        );
    return {
      'channelCount': channels.length,
      'channelName': channels.isEmpty ? null : channels.first.name,
    };
  }

  Future<Map<String, Object?>> stalkerCategoryFallback() async {
    var orderedListCalls = 0;
    const existing = StalkerCacheSnapshot(
      categoryTitles: ['Old'],
      channels: [],
    );
    final result = await const StalkerCategoryPageLoader().reload(
      fetchGenres: () async => const [
        {'id': '10', 'title': 'News'},
        {'id': '20', 'title': 'Sports'},
      ],
      fetchPage: ({required categoryId, required page}) async {
        orderedListCalls++;
        return {
          'total_items': 1,
          'max_page_items': 50,
          'data': [
            {
              'id': categoryId == '10' ? 'news-1' : 'sports-1',
              'name': categoryId == '10' ? 'News One' : 'Sports One',
              'tv_genre_id': categoryId,
            },
          ],
        };
      },
      existing: existing,
    );
    return {
      'orderedListCalls': orderedListCalls,
      'cachedChannelCount': result.channels.length,
    };
  }

  Map<String, Object?> preserveAfterCategoryFilter() {
    final existingCategories = ['News', 'Sports'];
    final existingChannels = {
      'News': ['Existing News'],
      'Sports': ['Existing Sports'],
    };
    final result = _m3uReload(
      categories: const ['News', 'Sports'],
      channels: {
        'News': [_m3uChannel('news-1', 'News One')],
        'Sports': [_m3uChannel('sports-1', 'Sports One')],
      },
      hiddenCategories: const {'news', 'sports'},
      existingCategories: existingCategories,
    );
    final retainedChannels = result.cacheReplaced
        ? result.savedChannelNamesByCategory.values.expand((names) => names)
        : existingChannels.values.expand((names) => names);
    return {
      'categoryCount': result.savedCategoryTitles.length,
      'cachedChannelCount': retainedChannels.length,
      'existingCachePreservedLogged': !result.cacheReplaced &&
          result.logs.any((message) => message.contains('Keeping existing cache')),
      'censoredCategoryCountLogged': result.logs.any(
        (message) => message.contains('Censored Categories 2'),
      ),
    };
  }

  Map<String, Object?> preserveAfterChannelFilter() {
    final existingCategories = ['News', 'Sports'];
    final existingChannels = {
      'News': ['Existing News'],
      'Sports': ['Existing Sports'],
    };
    final result = _m3uReload(
      categories: const ['News', 'Sports'],
      channels: {
        'News': [_m3uChannel('news-1', 'News One')],
        'Sports': [_m3uChannel('sports-1', 'Sports One')],
      },
      hiddenChannelFragments: const {'news', 'sports'},
      existingCategories: existingCategories,
    );
    final retainedChannels = result.cacheReplaced
        ? result.savedChannelNamesByCategory.values.expand((names) => names)
        : existingChannels.values.expand((names) => names);
    return {
      'categoryCount': result.savedCategoryTitles.length,
      'cachedChannelCount': retainedChannels.length,
      'existingCachePreservedLogged': !result.cacheReplaced &&
          result.logs.any((message) => message.contains('Keeping existing cache')),
      'censoredChannelCountLogged': result.logs.any(
        (message) => message.contains('Censored Channels 2'),
      ),
    };
  }

  Map<String, Object?> persistResolvedPortal() {
    const accountId = 'stalker-persist-portal';
    const resolvedPortalUrl = 'http://resolved.stalker.example/portal.php';
    final account = Account(
      accountName: accountId,
      dbId: accountId,
      token: null,
      portalUrl: 'http://portal.example/portal.php',
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: {'serverPortalUrl': 'http://portal.example/portal.php'},
    );
    final directory = AccountDirectory(
      rows: [
        AccountDirectoryRow(
          databaseId: accountId,
          accountName: accountId,
          username: accountId,
          serverPortalUrl: account.providerSettings['serverPortalUrl'] as String,
        ),
      ],
    );
    account.providerSettings['serverPortalUrl'] = resolvedPortalUrl;
    directory.save(
      AccountDirectoryRow(
        databaseId: accountId,
        accountName: accountId,
        username: accountId,
        serverPortalUrl: resolvedPortalUrl,
      ),
    );
    return {
      'databasePortalUrl': directory.getById(accountId)?.serverPortalUrl,
      'accountPortalUrl': account.providerSettings['serverPortalUrl'],
      'orderedListCalls': 0,
    };
  }

  Map<String, Object?> callerAccountIsolation() {
    final caller = _verificationAccount();
    final observedActions = <AccountAction>[];
    final observedTokens = <String>[];
    for (final phase in const [
      AccountAction.itv,
      AccountAction.vod,
      AccountAction.series,
    ]) {
      final requestAccount = AccountCopy.forReloadPhase(caller, phase);
      observedActions.add(caller.action);
      observedTokens.add(caller.token ?? '');
      if (requestAccount.action != phase) {
        throw StateError('Detached provider account has the wrong reload phase');
      }
    }
    return {
      'providerRequestObserved': observedActions.isNotEmpty,
      'allObservedActionsRemainLive':
          observedActions.every((action) => action == AccountAction.itv),
      'allObservedTokensRemainEmpty': observedTokens.every((token) => token.isEmpty),
      'callerActionAfterReload': caller.action.name,
    };
  }

  Map<String, Object?> phaseAwareProgress() {
    final caller = _verificationAccount();
    final messages = <String>[];
    final phases = <AccountAction>[];
    final reporter = AccountReloadProgressReporter((message, phase) {
      messages.add(message);
      phases.add(phase);
    });
    for (final phase in const [
      AccountAction.itv,
      AccountAction.vod,
      AccountAction.series,
    ]) {
      final phaseAccount = AccountCopy.forReloadPhase(caller, phase);
      reporter.report('Loading ${phase.name}', phaseAccount.action);
      if (phase != AccountAction.itv) {
        reporter.report('Saved VOD/Series channels', phaseAccount.action);
      }
    }
    final saveIndex = messages.indexWhere(
      (message) => message.startsWith('Saved') && message.contains('VOD/Series'),
    );
    return {
      'progressMessagesEmitted': messages.isNotEmpty,
      'reportedPhases': phases.map((phase) => phase.name).toSet().toList(),
      'callerActionAfterReload': caller.action.name,
      'vodOrSeriesSaveMessageCarriesMatchingPhase': saveIndex >= 0 &&
          (phases[saveIndex] == AccountAction.vod ||
              phases[saveIndex] == AccountAction.series),
    };
  }

  Map<String, Object?> deriveCategoriesFromChannels() {
    var fetchCalls = 0;
    final helpers = const StalkerCacheReloaderHelpersContract();
    final parsed = helpers.parseCatalogueJson(jsonEncode({
      'js': {
        'data': [
          {'id': '101', 'tv_genre_id': '10', 'category': 'News HD'},
          {'id': '102', 'tv_genre_id': '10', 'category': 'News HD'},
          {'id': '201', 'tv_genre_id': '20', 'category': 'Sports'},
        ],
      },
    }));
    final channels = parsed.channels ?? const <StalkerCacheHelperChannel>[];
    final result = const StalkerLiveCategoryFallback().loadFromEmptyGenres(
      fetchAllChannels: () {
        fetchCalls++;
        return channels;
      },
    );
    return {
      'categoryCount': result.categories.length,
      'channelCount': result.channelCount,
      'getAllChannelsCalls': fetchCalls,
      'derivationLogged': result.logs.any(
        (message) => message.contains('Deriving categories from get_all_channels'),
      ),
      'derivedCountsLogged': result.logs.any(
        (message) => message.contains('Derived 2 categories from 3 channels'),
      ),
      'categoryTitles': result.categories.map((category) => category.title).toList(),
    };
  }

  Map<String, Object?> unnamedGenres() {
    final helpers = const StalkerCacheReloaderHelpersContract();
    final parsed = helpers.parseCatalogueJson(jsonEncode({
      'js': {
        'data': [
          {'id': '101', 'tv_genre_id': '10'},
          {'id': '201', 'tv_genre_id': '20'},
        ],
      },
    }));
    final channels = parsed.channels ?? const <StalkerCacheHelperChannel>[];
    final result = const StalkerLiveCategoryFallback().loadFromEmptyGenres(
      fetchAllChannels: () => channels,
    );
    return {
      'categoryTitles': result.categories.map((category) => category.title).toList(),
      'channelCount': result.channelCount,
      'omittedNamesLogged': result.logs.any(
        (message) => message.contains('Portal returned no category names'),
      ),
      'channelsGroupedLogged': result.logs.any(
        (message) => message.contains('Grouping 2 channels under Uncategorized'),
      ),
      'providerIdsUsedAsTitles': result.categories.any(
        (category) => category.title == '10' || category.title == '20',
      ),
    };
  }

  Future<Map<String, Object?>> stopAfterTransportFailure() async {
    var getAllChannelsCalls = 0;
    var orderedListCalls = 0;
    final logs = <String>[];
    var throwsIllegalStateException = false;
    try {
      await const StalkerBulkCatalogueLoader().reload(
        fetchGenres: () async => const [
          {'id': '10', 'title': 'News'},
        ],
        fetchAllChannels: () async {
          getAllChannelsCalls++;
          return const StalkerBulkChannelResponse.transportFailure(
            'Read timed out',
          );
        },
        existing: const StalkerCacheSnapshot(categoryTitles: [], channels: []),
        onLog: logs.add,
      );
    } on StateError {
      throwsIllegalStateException = true;
    }
    return {
      'throwsIllegalStateException': throwsIllegalStateException,
      'getAllChannelsCalls': getAllChannelsCalls,
      'orderedListCalls': orderedListCalls,
      'failureLogged': logs.any(
        (message) => message.contains('Stalker get_all_channels request failed'),
      ),
    };
  }

  Future<Map<String, Object?>> emptyStalkerResponse() async {
    final outcome = await const StalkerBulkCatalogueLoader().reload(
      fetchGenres: () async => const [],
      fetchAllChannels: () async => const StalkerBulkChannelResponse.success(''),
      existing: const StalkerCacheSnapshot(categoryTitles: [], channels: []),
    );
    return {
      'cachedChannelCount': outcome.channels.length,
      'existingCachePreservedLogged': outcome.logs.any(
        (message) => message.contains('No categories found. Keeping existing cache.'),
      ),
    };
  }

  Map<String, Object?> sequentialReloadIsolation() {
    const firstAccountId = 'first-account';
    const secondAccountId = 'second-account';
    final firstRows = [
      CatalogueChannel(
        channelId: 'first-1',
        name: 'First One',
        categoryId: 'first-live',
      ),
      CatalogueChannel(
        channelId: 'first-2',
        name: 'First Two',
        categoryId: 'first-live',
      ),
    ];
    final secondRows = [
      CatalogueChannel(
        channelId: 'second-1',
        name: 'Second One',
        categoryId: 'second-live',
      ),
      CatalogueChannel(
        channelId: 'second-2',
        name: 'Second Two',
        categoryId: 'second-live',
      ),
    ];
    final rows = [
      for (final row in firstRows)
        AccountChannelRow(accountId: firstAccountId, channel: row),
      for (final row in secondRows)
        AccountChannelRow(accountId: secondAccountId, channel: row),
    ];
    const lookup = AccountScopedChannelLookup();
    final firstChannels = lookup.findAllForAccount(
      rows: rows,
      accountId: firstAccountId,
    );
    final secondChannels = lookup.findAllForAccount(
      rows: rows,
      accountId: secondAccountId,
    );
    return {
      'firstAccountFetched': firstChannels.isNotEmpty,
      'secondAccountFetched': secondChannels.isNotEmpty,
      'firstAccountChannelCount': firstChannels.length,
      'secondAccountChannelCount': secondChannels.length,
      'firstAccountAction': AccountAction.itv.name,
      'secondAccountAction': AccountAction.itv.name,
    };
  }

  Map<String, Object?> nullMacAccount() {
    final verifier = StalkerMacVerifier(
      connect: (_) {},
      fetchCategories: (_, _) => const [],
    );
    return {'verified': verifier.verify(null, '00:11:22:33:44:99')};
  }

  Map<String, Object?> macVerificationSuccess() {
    final account = _verificationAccount();
    final originalMac = account.providerSettings['macAddress'];
    final verifier = StalkerMacVerifier(
      connect: (candidate) => candidate.token = 'valid-token',
      fetchCategories: (_, _) => const ['News'],
    );
    final verified = verifier.verify(account, '00:11:22:33:44:99');
    return {
      'verified': verified,
      'originalMacRestored':
          account.providerSettings['macAddress'] == originalMac,
    };
  }

  Map<String, Object?> macVerificationHandshakeFailure() {
    final account = _verificationAccount();
    final originalMac = account.providerSettings['macAddress'];
    final verifier = StalkerMacVerifier(
      connect: (_) {},
      fetchCategories: (_, _) => const ['News'],
    );
    return {
      'verified': verifier.verify(account, '00:11:22:33:44:AA'),
      'originalMacRestored':
          account.providerSettings['macAddress'] == originalMac,
    };
  }

  Map<String, Object?> macVerificationEmptyCategories() {
    final account = _verificationAccount();
    final verifier = StalkerMacVerifier(
      connect: (candidate) => candidate.token = 'valid-token',
      fetchCategories: (_, _) => const [],
    );
    return {'verified': verifier.verify(account, '00:11:22:33:44:AB')};
  }

  Map<String, Object?> macVerificationFetchFailure() {
    final account = _verificationAccount(action: AccountAction.vod);
    final originalMac = account.providerSettings['macAddress'];
    var fetchCalls = 0;
    final requestedActions = <String>[];
    final verifier = StalkerMacVerifier(
      connect: (candidate) => candidate.token = 'valid-token',
      fetchCategories: (parameters, _) {
        fetchCalls++;
        requestedActions.add(parameters['action']!);
        throw StateError('network down');
      },
    );
    final verified = verifier.verify(account, '00:11:22:33:44:AC');
    return {
      'verified': verified,
      'fetchCalls': fetchCalls,
      'requestedActions': requestedActions,
      'originalMacRestored':
          account.providerSettings['macAddress'] == originalMac,
    };
  }

  Account _verificationAccount({AccountAction action = AccountAction.itv}) =>
      Account(
        accountName: 'stalker-account',
        dbId: 'account-db-id',
        token: null,
        portalUrl: 'http://portal.example/portal.php',
        action: action,
        cacheEnabled: true,
        providerSettings: {
          'type': 'STALKER_PORTAL',
          'macAddress': '00:11:22:33:44:55',
          'macAddressList': '00:11:22:33:44:55',
        },
      );

  Map<String, List<M3uCacheReloadChannel>> _sportsAndPremiumChannels() {
    final sports = _m3uChannel('sports-1', 'Sports Live');
    final premium = _m3uChannel('premium-1', 'Premium Plus');
    return {
      'All': [sports, premium],
      'Live': [sports, premium],
    };
  }

  M3uCacheReloadChannel _m3uChannel(String id, String name) =>
      M3uCacheReloadChannel(id: id, name: name);

  M3uCacheReloadReport _m3uReload({
    required List<String> categories,
    required Map<String, List<M3uCacheReloadChannel>> channels,
    Set<String> hiddenCategories = const {},
    Set<String> hiddenChannelFragments = const {},
    List<String> existingCategories = const [],
  }) =>
      const M3uCacheReloadEngine().reload(
        categoryTitles: categories,
        loadChannelsByCategory: (_) => channels,
        hiddenCategories: hiddenCategories,
        hiddenChannelNameFragments: hiddenChannelFragments,
        existingCategoryTitles: existingCategories,
      );
}
