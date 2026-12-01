import 'package:desktop_flutter/backend/bookmark_crud_contract.dart';
import 'package:test/test.dart';

void main() {
  group('BookmarkCrudFlowTest', () {
    test('testBookmarkServiceCrudAndJsonFlow', () {
      final service = BookmarkCrudServiceContract();
      expect(service.readToJson(), '[]');
      final bookmark = _bookmark(id: '', account: 'acc-flow', channelId: 'ch-1', name: 'Sports One',
          categoryId: 'cat-1', categoryJson: '{"id":"cat-1"}', channelJson: '{"id":"ch-1"}',
          drmType: 'widevine', drmLicense: 'http://license', inputstreamAddon: 'addon', manifestType: 'hls');
      service.save(bookmark);
      expect(service.isBookmarked(bookmark), isTrue);
      final byKey = service.getByComposite(bookmark)!;
      expect(byKey.id, isNotEmpty);
      expect(byKey.logo, 'logo');
      expect(byKey.drmType, 'widevine');
      expect(byKey.drmLicense, 'http://license');
      expect(byKey.inputstreamAddon, 'addon');
      expect(byKey.manifestType, 'hls');
      expect(byKey.accountAction, 'itv');
      final byId = service.getById(byKey.id)!;
      expect(byId.channelName, 'Sports One');
      expect(byId.logo, 'logo');
      expect(service.readToJson(), startsWith('['));
      expect(service.readToJson(), contains('Sports One'));
      service.toggle(bookmark);
      expect(service.isBookmarked(bookmark), isFalse);
      expect(service.readToJson(), '[]');
      service.toggle(bookmark);
      expect(service.isBookmarked(bookmark), isTrue);
      service.remove(service.getByComposite(bookmark)!.id);
      expect(service.isBookmarked(bookmark), isFalse);
    });

    test('testBookmarkCategoryAndOrderingFlow', () {
      final service = BookmarkCrudServiceContract();
      service.addCategory(const BookmarkCrudCategory(id: '', name: 'My Favorites'));
      final savedCategory = service.categories.firstWhere((c) => c.name == 'My Favorites');
      expect(savedCategory.id, isNotEmpty);
      for (final item in [
        _bookmark(id: 'b1', account: 'acc-order', channelId: 'ch-1', name: 'One', categoryId: 'cat-order'),
        _bookmark(id: 'b2', account: 'acc-order', channelId: 'ch-2', name: 'Two', categoryId: 'cat-order'),
        _bookmark(id: 'b3', account: 'acc-order', channelId: 'ch-3', name: 'Three', categoryId: 'cat-order'),
      ]) { service.save(item); }
      final initial = service.getByCategory('cat-order');
      expect(initial, hasLength(3));
      expect(initial.map((b) => b.channelName), ['One', 'Two', 'Three']);
      service.saveOrder([initial[2].id, initial[1].id, initial[0].id]);
      expect(service.getByCategory('cat-order').map((b) => b.channelName), ['Three', 'Two', 'One']);
      service.saveOrder(service.getByCategory('cat-order').map((b) => b.id).toList());
      expect(service.read(), hasLength(3));
      expect(service.read().map((b) => b.channelName), ['Three', 'Two', 'One']);
      expect(service.displayOrders(service.read().map((b) => b.id).toList()), [1, 2, 3]);
      service.deleteOrder(initial.first.id, 'cat-order');
      expect(service.getByCategory('cat-order'), hasLength(3));
      service.updateOrder(initial[2].id, 1);
      final other = _bookmark(id: 'b4', account: 'acc-order', channelId: 'ch-4', name: 'Four', categoryId: 'cat-other');
      service.save(other);
      expect(service.read().map((b) => b.channelName), ['Three', 'Two', 'One', 'Four']);
      service.removeCategory(savedCategory);
      expect(service.categories.any((c) => c.name == 'My Favorites'), isFalse);
    });

    test('clearRecentBookmarks_removesHistoryAndCompactsDatabase', () {
      final service = BookmarkCrudServiceContract();
      service.recordRecent(_bookmark(id: 'recent:1', account: 'recent-clear-account', channelId: 'recent-clear-channel', name: 'Recent item'));
      service.clearRecent();
      expect(service.recentBookmarks, isEmpty);
      expect(service.sqliteFreelistCount, 0);
    });

    test('testBookmarkChangeRevisionIncrementsOnMutations', () {
      final service = BookmarkCrudServiceContract();
      final start = service.changeRevision;
      service.save(_bookmark(id: 'rev', account: 'acc-rev', channelId: 'ch-rev-1', name: 'Revision One'));
      final saved = service.getByComposite(_bookmark(id: '', account: 'acc-rev', channelId: 'ch-rev-1', name: 'Revision One'))!;
      final afterSave = service.changeRevision;
      expect(afterSave, greaterThan(start));
      service.saveOrder([saved.id]);
      final afterReorder = service.changeRevision;
      expect(afterReorder, greaterThan(afterSave));
      service.addCategory(const BookmarkCrudCategory(id: '', name: 'Rev Category'));
      final afterAdd = service.changeRevision;
      expect(afterAdd, greaterThan(afterReorder));
      final category = service.categories.firstWhere((c) => c.name == 'Rev Category');
      service.removeCategory(category);
      final afterRemoveCategory = service.changeRevision;
      expect(afterRemoveCategory, greaterThan(afterAdd));
      service.remove(saved.id);
      expect(service.changeRevision, greaterThan(afterRemoveCategory));
    });

    test('testUpdatingBookmarkDoesNotChangeGlobalOrder', () {
      final service = BookmarkCrudServiceContract();
      service.save(_bookmark(id: 'first', account: 'acc-update', channelId: 'ch-1', name: 'One', categoryId: 'cat-a'));
      service.save(_bookmark(id: 'second', account: 'acc-update', channelId: 'ch-2', name: 'Two', categoryId: 'cat-b'));
      expect(service.read().map((b) => b.channelName), ['One', 'Two']);
      final first = service.getById('first')!;
      service.save(_bookmark(id: first.id, account: first.accountName, channelId: first.channelId, name: first.channelName, command: 'cmd://1-updated', categoryId: 'cat-a'));
      expect(service.read().map((b) => b.channelName), ['One', 'Two']);
      expect(service.displayOrders(service.read().map((b) => b.id).toList()), [1, 2]);
    });

    test('testBookmarkPaginationJsonAndDbPages', () {
      final service = BookmarkCrudServiceContract();
      for (var i = 1; i <= 60; i++) {
        service.save(_bookmark(id: 'page-$i', account: 'acc-page', channelId: 'ch-$i', name: 'Ch $i'));
      }
      expect(service.readToJson(), contains('Ch 60'));
      expect(service.readToJson(offset: 0, limit: 25), isNotEmpty);
      expect(service.page(0, 25), hasLength(25));
      expect(service.page(25, 25), hasLength(25));
      expect(service.page(50, 25), hasLength(10));
      expect(service.page(0, 25).first.channelName, 'Ch 1');
      expect(service.page(25, 25).first.channelName, 'Ch 26');
      expect(service.page(50, 25).first.channelName, 'Ch 51');
      expect(service.readToJson(offset: 0, limit: 25), contains('Ch 1'));
      expect(service.readToJson(offset: 25, limit: 25), contains('Ch 26'));
      expect(service.readToJson(offset: 50, limit: 25), contains('Ch 51'));
      expect(service.readToJson(offset: 75, limit: 25), '[]');
    });

    test('testDeletingBookmarkRemovesItsOrderRows', () {
      final service = BookmarkCrudServiceContract();
      service.save(_bookmark(id: 'delete-order', account: 'acc-delete-order', channelId: 'ch-1', name: 'One'));
      final saved = service.getById('delete-order')!;
      expect(service.orderRowCount(saved.id), 1);
      service.remove(saved.id);
      expect(service.orderRowCount(saved.id), 0);
    });

    test('testGlobalOrderRemainsConsistentWhenCategoryViewsFilterIt', () {
      final service = BookmarkCrudServiceContract();
      service.save(_bookmark(id: 'a1', account: 'acc-global', channelId: 'ch-1', name: 'A One', categoryId: 'cat-a'));
      service.save(_bookmark(id: 'b1', account: 'acc-global', channelId: 'ch-2', name: 'B One', categoryId: 'cat-b'));
      service.save(_bookmark(id: 'a2', account: 'acc-global', channelId: 'ch-3', name: 'A Two', categoryId: 'cat-a'));
      service.saveOrder(['a2', 'b1', 'a1']);
      expect(service.read().map((b) => b.channelName), ['A Two', 'B One', 'A One']);
      expect(service.getByCategory('cat-a').map((b) => b.channelName), ['A Two', 'A One']);
      expect(service.getByCategory('cat-b').map((b) => b.channelName), ['B One']);
    });

    test('testBookmarkDbDeleteAndUpdateFlow', () {
      final service = BookmarkCrudServiceContract();
      final first = _bookmark(id: 'movie', account: 'acc-delete', channelId: 'm-1', name: 'Movie One', categoryId: 'cat-movie',
          accountAction: 'vod', drmType: 'widevine', drmLicense: 'http://license/1', clearKeysJson: '{"kid":"key"}',
          inputstreamAddon: 'addon-v1', manifestType: 'dash', categoryJson: '{"cat":"movie"}',
          channelJson: '{"channel":"m-1"}', vodJson: '{"vod":"m-1"}', seriesJson: '{"series":"m-1"}');
      service.saveDirect(first);
      final fromDb = service.getByComposite(first)!;
      expect(fromDb.accountAction, 'vod');
      expect(fromDb.manifestType, 'dash');
      service.saveDirect(_bookmark(id: fromDb.id, account: fromDb.accountName, channelId: fromDb.channelId, name: fromDb.channelName,
          command: 'cmd://movie-1-updated', categoryId: 'cat-movie'));
      expect(service.getById(fromDb.id)!.command, 'cmd://movie-1-updated');
      expect(service.getByCategory('cat-movie'), hasLength(1));
      final second = _bookmark(id: 'series', account: 'acc-delete', channelId: 's-1', name: 'Series One', categoryId: 'cat-series');
      service.saveDirect(second);
      expect(service.read(), hasLength(2));
      service.remove('series');
      expect(service.getById('series'), isNull);
      service.remove(fromDb.id);
      expect(service.getById(fromDb.id), isNull);
      service.saveDirect(_bookmark(id: 'other', account: 'acc-other', channelId: 'sp-1', name: 'Sports One'));
      expect(service.read(), hasLength(1));
      expect(service.getById('missing'), isNull);
      service.deleteByAccountName('acc-other');
      expect(service.read(), isEmpty);
    });

    test('testBookmarkOrderCategoryOperationsAndDisplayOrderHelpers', () {
      final service = BookmarkCrudServiceContract();
      expect(service.nextDisplayOrder(), 1);
      service.saveDirect(_bookmark(id: 'cat-first', account: 'acc-cat-order', channelId: 'ch-1', name: 'One', categoryId: 'cat-a'));
      service.saveDirect(_bookmark(id: 'cat-second', account: 'acc-cat-order', channelId: 'ch-2', name: 'Two'));
      expect(service.nextDisplayOrder(), 1);
      service.updateOrders({'cat-first': 7});
      expect(service.nextDisplayOrder(), 8);
      service.updateOrders({'cat-second': 9});
      expect(service.nextDisplayOrder(), 10);
      service.deleteOrder('cat-first', null);
      expect(service.orderRowCount('cat-first'), 0);
      service.deleteOrdersByCategory(null);
      expect(service.orderRowCount('cat-first'), 0);
      expect(service.orderRowCount('cat-second'), 0);
      service.updateOrders({'cat-second': 2, 'cat-first': 1, ' ': 3});
      expect(service.displayOrders(['cat-first', 'cat-second']), [1, 2]);
      service.addCategory(const BookmarkCrudCategory(id: '', name: 'Category Ops'));
      final category = service.categories.firstWhere((c) => c.name == 'Category Ops');
      expect(category.id, isNotEmpty);
      service.removeCategory(category);
      expect(service.categories.any((c) => c.name == 'Category Ops'), isFalse);
      service.deleteAllOrders('cat-first');
      service.deleteAllOrders('cat-second');
    });

    test('testBookmarkIdentityLookupSupportsAllCategoryViews', () {
      final service = BookmarkCrudServiceContract();
      final sports = _bookmark(id: 'sports', account: 'acc-all', channelId: 'ch-42', name: 'The Channel', categoryId: 'cat-sports', categoryTitle: 'Sports');
      service.save(sports);
      expect(service.isBookmarked(sports), isTrue);
      expect(service.getByComposite(sports), isNotNull);
      final all = _bookmark(id: '', account: 'acc-all', channelId: 'ch-42', name: 'The Channel', categoryId: 'all', categoryTitle: 'All');
      service.toggle(all);
      expect(service.isBookmarked(sports), isTrue);
      expect(service.getByComposite(all), isNotNull);
    });

    test('testBatchSaveForSelectedChannelsAddsNewBookmarksAndUpdatesExistingCategoryInPlace', () {
      final service = BookmarkCrudServiceContract();
      final first = _bookmark(id: 'existing', account: 'acc-batch-save', channelId: 'ch-1', name: 'News One', categoryId: 'fav-a');
      service.save(first);
      final before = service.getByComposite(first)!;
      service.batchSave([
        _bookmark(id: before.id, account: 'acc-batch-save', channelId: 'ch-1', name: 'News One', categoryId: 'fav-b'),
        _bookmark(id: 'new', account: 'acc-batch-save', channelId: 'ch-2', name: 'News Two', categoryId: 'fav-b'),
      ]);
      expect(service.read(), hasLength(2));
      final updated = service.getByComposite(_bookmark(id: '', account: 'acc-batch-save', channelId: 'ch-1', name: 'News One', categoryId: 'fav-b'))!;
      expect(updated.id, before.id);
      expect(updated.categoryId, 'fav-b');
      final added = service.getByComposite(_bookmark(id: '', account: 'acc-batch-save', channelId: 'ch-2', name: 'News Two', categoryId: 'fav-b'))!;
      expect(added.categoryId, 'fav-b');
      expect(service.getByCategory('fav-a'), isEmpty);
      expect(service.getByCategory('fav-b').map((b) => b.channelName), ['News One', 'News Two']);
    });

    test('testBatchRemoveForSelectedChannelsDeletesOnlyExistingBookmarksFromSelection', () {
      final service = BookmarkCrudServiceContract();
      final one = _bookmark(id: 'one', account: 'acc-batch-remove', channelId: 'ch-11', name: 'Sports One', categoryId: 'fav-sports');
      final two = _bookmark(id: 'two', account: 'acc-batch-remove', channelId: 'ch-12', name: 'Sports Two', categoryId: 'fav-sports');
      final outside = _bookmark(id: 'outside', account: 'acc-batch-remove', channelId: 'ch-99', name: 'Sports Other', categoryId: 'fav-sports');
      service.save(one); service.save(two); service.save(outside);
      service.batchRemove([service.getByComposite(one)!, service.getByComposite(two)!]);
      expect(service.getByComposite(one), isNull);
      expect(service.getByComposite(two), isNull);
      expect(service.getByComposite(_bookmark(id: '', account: 'acc-batch-remove', channelId: 'ch-13', name: 'Sports Three', categoryId: 'fav-sports')), isNull);
      expect(service.getByComposite(outside), isNotNull);
      expect(service.read().map((b) => b.channelName), ['Sports Other']);
    });
  });
}

BookmarkCrudRecord _bookmark({
  required String id,
  required String account,
  required String channelId,
  required String name,
  String command = 'cmd',
  String? categoryId,
  String categoryTitle = '',
  String? drmType,
  String? drmLicense,
  String? clearKeysJson,
  String? inputstreamAddon,
  String? manifestType,
  String categoryJson = '',
  String channelJson = '',
  String vodJson = '',
  String seriesJson = '',
  String accountAction = 'itv',
}) => BookmarkCrudRecord(
  id: id, accountName: account, categoryTitle: categoryTitle, channelId: channelId,
  channelName: name, command: command, categoryId: categoryId, logo: 'logo',
  drmType: drmType, drmLicense: drmLicense, clearKeysJson: clearKeysJson,
  inputstreamAddon: inputstreamAddon, manifestType: manifestType,
  categoryJson: categoryJson, channelJson: channelJson, vodJson: vodJson,
  seriesJson: seriesJson, accountAction: accountAction,
);
