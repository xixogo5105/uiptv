import 'dart:convert';

import 'package:desktop_flutter/backend/bookmarks_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpBookmarksJsonServerTest', () {
    test('bookmarksServer_postGetDelete_roundTripWorks', () {
      final store = _BookmarkStore();
      final handler = store.handler();
      final payload = {
        'accountId': 'account-row',
        'categoryId': 'category-db-id',
        'mode': 'itv',
        'channelId': 'ch-100',
        'name': 'Sports One',
        'cmd': 'ffmpeg http://stream/100.ts',
        'logo': 'http://img/100.png',
      };

      final post = handler.handle(
        method: 'POST',
        requestTarget: '/bookmarks',
        body: jsonEncode(payload),
      );

      expect(post.statusCode, 200);
      final postResponse = jsonDecode(post.body) as Map<String, dynamic>;
      expect(postResponse['status'], 'ok');
      expect(postResponse['action'], anyOf('saved', 'exists'));
      final bookmarkId = postResponse['bookmarkId'] as String;
      expect(bookmarkId, isNotEmpty);

      final get = handler.handle(method: 'GET', requestTarget: '/bookmarks');
      expect(get.statusCode, 200);
      final afterPost = jsonDecode(get.body) as List<dynamic>;
      expect(afterPost, hasLength(1));
      expect(afterPost.single['channelName'], 'Sports One');

      final deleted = handler.handle(
        method: 'DELETE',
        requestTarget: '/bookmarks?bookmarkId=$bookmarkId',
      );
      expect(deleted.statusCode, 200);
      expect((jsonDecode(deleted.body) as Map)['status'], 'ok');

      final afterDelete = handler.handle(
        method: 'GET',
        requestTarget: '/bookmarks',
      );
      expect(afterDelete.statusCode, 200);
      expect(jsonDecode(afterDelete.body), isEmpty);
    });

    test('bookmarksServer_getCategories_andPutOrder_updatesBookmarkOrder', () {
      final store = _BookmarkStore();
      final handler = store.handler();

      final categoriesResponse = handler.handle(
        method: 'GET',
        requestTarget: '/bookmarks?view=categories',
      );
      expect(categoriesResponse.statusCode, 200);
      expect(jsonDecode(categoriesResponse.body), hasLength(2));

      for (var index = 0; index < 3; index++) {
        final response = handler.handle(
          method: 'POST',
          requestTarget: '/bookmarks',
          body: jsonEncode({
            'accountId': 'account-row',
            'categoryId': 'category-db-id',
            'mode': 'itv',
            'channelId': 'ch-${200 + index}',
            'name': 'Sports ${['One', 'Two', 'Three'][index]}',
            'cmd': 'ffmpeg http://stream/${200 + index}.ts',
          }),
        );
        expect(response.statusCode, 200);
      }

      final before = jsonDecode(
        handler.handle(method: 'GET', requestTarget: '/bookmarks').body,
      ) as List<dynamic>;
      expect(before, hasLength(3));
      final order = <String, int>{
        before[2]['dbId'] as String: 1,
        before[1]['dbId'] as String: 2,
        before[0]['dbId'] as String: 3,
      };

      final reordered = handler.handle(
        method: 'PUT',
        requestTarget: '/bookmarks',
        body: jsonEncode({'bookmarkOrders': order}),
      );
      expect(reordered.statusCode, 200);
      expect((jsonDecode(reordered.body) as Map)['action'], 'reordered');

      final after = jsonDecode(
        handler.handle(method: 'GET', requestTarget: '/bookmarks').body,
      ) as List<dynamic>;
      expect(after.map((row) => row['channelName']).toList(), [
        'Sports Three',
        'Sports Two',
        'Sports One',
      ]);
    });

    test('bookmarksServer_putOrder_rejectsEmptyPayload', () {
      final handler = _BookmarkStore().handler();

      final response = handler.handle(
        method: 'PUT',
        requestTarget: '/bookmarks',
        body: jsonEncode({}),
      );

      expect(response.statusCode, 400);
      expect(response.body, contains('bookmarkOrders is required'));
    });

    test('bookmarksServer_putOrder_ignoresInvalidEntriesAndKeepsOtherBookmarksVisible', () {
      final store = _BookmarkStore();
      final handler = store.handler();
      for (var index = 0; index < 3; index++) {
        handler.handle(
          method: 'POST',
          requestTarget: '/bookmarks',
          body: jsonEncode({
            'accountId': 'account-row',
            'categoryId': 'category-db-id',
            'mode': 'itv',
            'channelId': 'ch-invalid-${200 + index}',
            'name': 'Sports ${['One', 'Two', 'Three'][index]}',
            'cmd': 'ffmpeg http://stream/${200 + index}.ts',
          }),
        );
      }

      final before = jsonDecode(
        handler.handle(method: 'GET', requestTarget: '/bookmarks').body,
      ) as List<dynamic>;
      final namesById = {
        for (final row in before)
          (row as Map<String, dynamic>)['dbId'] as String:
              row['channelName'] as String,
      };
      final firstId = before.first['dbId'] as String;

      final response = handler.handle(
        method: 'PUT',
        requestTarget: '/bookmarks',
        body: jsonEncode({
          'bookmarkOrders': {firstId: 1, ' ': 2, 'missing-id': -3},
        }),
      );
      expect(response.statusCode, 200);
      expect(store.receivedOrders, {firstId: 1});

      final after = jsonDecode(
        handler.handle(method: 'GET', requestTarget: '/bookmarks').body,
      ) as List<dynamic>;
      expect(after, hasLength(3));
      expect(after.first['channelName'], namesById[firstId]);
    });
  });
}

class _BookmarkStore {
  final List<Map<String, Object?>> bookmarks = [];
  final List<Map<String, Object?>> categories = [
    {'name': 'Favorites A'},
    {'name': 'Favorites B'},
  ];
  Map<String, int> receivedOrders = {};
  int _nextId = 0;

  BookmarksHttpHandler handler() => BookmarksHttpHandler(
    listBookmarks: () => bookmarks,
    listCategories: () => categories,
    saveBookmark: (request) {
      final id = 'bookmark-${++_nextId}';
      bookmarks.add({'dbId': id, 'channelName': request['name']});
      return {'status': 'ok', 'action': 'saved', 'bookmarkId': id};
    },
    deleteBookmark: (id) {
      bookmarks.removeWhere((bookmark) => bookmark['dbId'] == id);
    },
    saveBookmarkOrders: (orders) {
      receivedOrders = Map<String, int>.of(orders);
      final orderById = {
        for (final row in bookmarks)
          row['dbId'] as String: orders[row['dbId']] ?? 100000,
      };
      bookmarks.sort(
        (left, right) =>
            orderById[left['dbId']]!.compareTo(orderById[right['dbId']]!),
      );
    },
  );
}
