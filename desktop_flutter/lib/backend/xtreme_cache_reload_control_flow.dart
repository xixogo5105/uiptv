enum XtremeReloadAction { itv, vod, series }

class XtremeReloadAccount {
  XtremeReloadAccount({required this.action});

  XtremeReloadAction action;
}

class SkipAccountReloadException implements Exception {
  const SkipAccountReloadException();
}

typedef XtremeCategoryFetch = List<String> Function(XtremeReloadAction action);
typedef XtremeChannelFetch = List<String> Function(String categoryId);

/// Ensures reload control-flow exceptions propagate while temporary modes unwind.
class XtremeCacheReloadControlFlow {
  const XtremeCacheReloadControlFlow();

  void reload({
    required XtremeReloadAccount account,
    required XtremeCategoryFetch fetchCategories,
    required XtremeChannelFetch fetchGlobalChannels,
    required XtremeChannelFetch fetchCategoryChannels,
    required void Function(String message) log,
  }) {
    final originalAction = account.action;
    try {
      final categories = fetchCategories(account.action);
      log('Found Categories ${categories.length}');

      if (account.action == XtremeReloadAction.itv) {
        final globalChannels = fetchGlobalChannels('');
        if (globalChannels.isEmpty) {
          for (final categoryId in categories) {
            fetchCategoryChannels(categoryId);
          }
        }

        for (final mode in [
          XtremeReloadAction.vod,
          XtremeReloadAction.series,
        ]) {
          account.action = mode;
          final modeCategories = fetchCategories(mode);
          log(
            'Found ${mode.name.toUpperCase()} Categories ${modeCategories.length}',
          );
        }
      } else {
        for (final categoryId in categories) {
          fetchCategoryChannels(categoryId);
        }
      }
    } finally {
      account.action = originalAction;
    }
  }
}
