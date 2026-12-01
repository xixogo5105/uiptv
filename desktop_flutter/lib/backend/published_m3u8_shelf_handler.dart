import 'dart:async';

import 'package:shelf/shelf.dart';

import 'bookmark_m3u8_http.dart';
import 'm3u8_publication_http.dart';

/// Adapts the public bookmark playlist and redirect routes to Shelf.
class PublishedM3u8ShelfHandler {
  const PublishedM3u8ShelfHandler({
    required this.bookmarkPlaylist,
    required this.getCategories,
    required this.getBookmarks,
    required this.bookmarkEntry,
    this.resolveBookmarkEntry,
  });

  final BookmarkM3u8HttpHandler bookmarkPlaylist;
  final List<BookmarkM3u8Category> Function() getCategories;
  final List<BookmarkM3u8Item> Function() getBookmarks;
  final PublishedM3u8BookmarkEntryHandler bookmarkEntry;
  final FutureOr<Response> Function(Request request)? resolveBookmarkEntry;

  Response call(Request request) {
    final uri = request.requestedUri;
    switch (uri.path) {
      case '/bookmarks.m3u8':
        return _handleBookmarkPlaylist(request);
      case '/bookmarkEntry.ts':
        return _handleBookmarkEntry(request, uri.toString());
      default:
        return Response.notFound('');
    }
  }

  FutureOr<Response> handle(Request request) {
    final resolver = resolveBookmarkEntry;
    if (request.requestedUri.path == '/bookmarkEntry.ts' && resolver != null) {
      return resolver(request);
    }
    return call(request);
  }

  Response _handleBookmarkPlaylist(Request request) {
    final response = bookmarkPlaylist.handle(
      host: request.headers['host'] ?? 'null',
      categories: getCategories(),
      bookmarks: getBookmarks(),
    );
    if (request.method != 'GET') {
      return Response(
        405,
        headers: const {'Allow': 'GET'},
      );
    }
    return Response(
      response.statusCode,
      body: response.body,
      headers: const {
        'Content-Type': 'vnd.apple.mpegurl',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET',
        'Access-Control-Allow-Headers': '*',
      },
    );
  }

  Response _handleBookmarkEntry(Request request, String requestTarget) {
    final result = bookmarkEntry.handle(
      method: request.method,
      requestTarget: requestTarget,
    );
    if (result.statusCode == 405) {
      return Response(
        405,
        headers: const {'Allow': 'GET, HEAD'},
      );
    }
    if (result.location != null) {
      return Response(
        result.statusCode,
        headers: {'Location': result.location!},
      );
    }
    if (result.body.isEmpty) return Response(result.statusCode);
    return Response(
      result.statusCode,
      body: result.body,
      headers: const {
        'Content-Type': 'text/plain; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
      },
    );
  }
}
