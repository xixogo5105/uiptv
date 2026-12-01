import 'package:desktop_flutter/backend/xtreme_cache_reload_control_flow.dart';
import 'package:test/test.dart';

void main() {
  const reloader = XtremeCacheReloadControlFlow();

  test('skipAccountReloadException_fromCategoryFetchIsNotSilentlyCaught', () {
    final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
    expect(
      () => reloader.reload(
        account: account,
        fetchCategories: (_) => ['vod-category', 'series-category'],
        fetchGlobalChannels: (_) => ['global-channel'],
        fetchCategoryChannels: (_) => ['category-channel'],
        log: (_) => throw const SkipAccountReloadException(),
      ),
      throwsA(isA<SkipAccountReloadException>()),
    );
    expect(account.action, XtremeReloadAction.itv);
  });

  test('skipAccountReloadException_fromVodModeRestoresAction', () {
    final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
    expect(
      () => reloader.reload(
        account: account,
        fetchCategories: (action) {
          if (action == XtremeReloadAction.vod) {
            throw const SkipAccountReloadException();
          }
          return const [];
        },
        fetchGlobalChannels: (_) => const [],
        fetchCategoryChannels: (_) => const [],
        log: (_) {},
      ),
      throwsA(isA<SkipAccountReloadException>()),
    );
    expect(account.action, XtremeReloadAction.itv);
  });

  test('skipAccountReloadException_fromSeriesModeRestoresAction', () {
    final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
    expect(
      () => reloader.reload(
        account: account,
        fetchCategories: (action) {
          if (action == XtremeReloadAction.series) {
            throw const SkipAccountReloadException();
          }
          return const [];
        },
        fetchGlobalChannels: (_) => const [],
        fetchCategoryChannels: (_) => const [],
        log: (_) {},
      ),
      throwsA(isA<SkipAccountReloadException>()),
    );
    expect(account.action, XtremeReloadAction.itv);
  });

  test(
    'skipAccountReloadException_fromXtremeGlobalLookupNotSilentlyCaught',
    () {
      final account = XtremeReloadAccount(action: XtremeReloadAction.itv);
      expect(
        () => reloader.reload(
          account: account,
          fetchCategories: (_) => const [],
          fetchGlobalChannels: (_) => throw const SkipAccountReloadException(),
          fetchCategoryChannels: (_) => const [],
          log: (_) {},
        ),
        throwsA(isA<SkipAccountReloadException>()),
      );
    },
  );
}
