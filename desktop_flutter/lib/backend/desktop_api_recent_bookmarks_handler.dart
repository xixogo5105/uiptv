import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'sqlite_recent_bookmark_store.dart';

class DesktopApiRecentBookmarksHandler {
  const DesktopApiRecentBookmarksHandler({required this.bookmarks});

  final SqliteRecentBookmarkStore bookmarks;

  Response call(Request request) {
    final method = request.method.toUpperCase();
    if (method == 'GET') {
      final items = bookmarks.list();
      return _json(200, {'items': items, 'count': items.length});
    }
    if (method == 'DELETE') {
      final bookmarkId = request.requestedUri.queryParameters['bookmarkId'];
      if (bookmarkId != null && bookmarkId.trim().isNotEmpty) {
        if (!bookmarks.remove(bookmarkId)) {
          return _json(404, {'error': 'Recent item not found'});
        }
      } else {
        bookmarks.clear();
      }
      return _json(200, {'status': 'ok'});
    }
    return Response(405, headers: const {'Allow': 'GET,DELETE'});
  }

  Response _json(int status, Object body) => Response(
    status,
    body: jsonEncode(body),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}
