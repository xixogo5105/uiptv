import 'package:desktop_flutter/backend/category_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('CategoryResolverTest', () {
    test('resolveCategories_addsAllForNonStalker', () {
      const account = CategoryResolverAccount(
        kind: CategoryProviderKind.m3u,
        cacheEnabled: true,
      );
      const sports = CategoryResolverCategory(
        databaseId: '10',
        providerId: 'sports',
        title: 'Sports',
      );

      final resolved = CategoryResolver().resolveCategories(account, const [
        sports,
      ], hasCachedLiveChannels: (_) => false);

      expect(resolved, hasLength(2));
      expect(resolved.first.databaseId, 'all');
      expect(resolved.first.title, 'All');
    });

    test('resolveCategories_filtersUncategorizedWithoutChannels', () {
      const account = CategoryResolverAccount(
        kind: CategoryProviderKind.m3u,
        cacheEnabled: true,
      );
      const uncategorized = CategoryResolverCategory(
        databaseId: 'uncat-db',
        providerId: 'uncategorized',
        title: 'Uncategorized',
      );
      const news = CategoryResolverCategory(
        databaseId: '11',
        providerId: 'news',
        title: 'News',
      );

      final resolved = CategoryResolver().resolveCategories(account, const [
        uncategorized,
        news,
      ], hasCachedLiveChannels: (id) => id != 'uncat-db');

      expect(resolved, hasLength(2));
      expect(resolved.first.title, 'All');
      expect(resolved.last.title, 'News');
    });

    test(
      'resolveCategories_keepsLiveUncategorizedCategoryWhenCachingIsDisabled',
      () {
        const account = CategoryResolverAccount(
          kind: CategoryProviderKind.m3u,
          cacheEnabled: false,
        );
        const uncategorized = CategoryResolverCategory(
          databaseId: 'live:cat-acc-live:uncat',
          providerId: 'uncategorized',
          title: 'Uncategorized',
        );

        final resolved = CategoryResolver().resolveCategories(account, const [
          uncategorized,
        ], hasCachedLiveChannels: (_) => false);

        expect(resolved, hasLength(2));
        expect(resolved.first.title, 'All');
        expect(resolved.last.title, 'Uncategorized');
      },
    );
  });
}
