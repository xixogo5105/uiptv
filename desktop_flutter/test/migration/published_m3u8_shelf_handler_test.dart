import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/bookmark_m3u8_http.dart';
import 'package:desktop_flutter/backend/m3u8_publication_http.dart';
import 'package:desktop_flutter/backend/published_m3u8_shelf_handler.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

void main() {
  group('PublishedM3u8ShelfHandlerTest', () {
    test('servesBookmarkPlaylistWithRequestHostAndJavaHeaders', () async {
      final handler = _handler();
      final response = handler.call(
        Request(
          'GET',
          Uri.parse('http://media.example:8090/bookmarks.m3u8'),
          headers: {'host': 'media.example:8090'},
        ),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(response.headers['access-control-allow-origin'], '*');
      expect(response.headers['access-control-allow-methods'], 'GET');
      expect(response.headers['access-control-allow-headers'], '*');
      expect(
        await _readUtf8Body(response),
        contains('http://media.example:8090/bookmarkEntry.ts?bookmarkId=b-1'),
      );
    });

    test('evaluatesPlaylistThenRejectsNonGetMethods', () {
      var categoriesRead = 0;
      final handler = _handler(onCategories: () => categoriesRead++);

      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/bookmarks.m3u8')),
      );

      expect(categoriesRead, 1);
      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET');
      expect(response.headers['access-control-allow-origin'], isNull);
    });

    test('redirectsBookmarkEntryForGetAndHead', () {
      final handler = _handler(
        bookmarkEntry: PublishedM3u8BookmarkEntryHandler(
          findBookmark: (id) => _publishedBookmark(id),
          globalResolutionEnabled: (_) => false,
          resolveMasterPlaylist: (_) => null,
        ),
      );

      for (final method in ['GET', 'HEAD']) {
        final response = handler.call(
          Request(
            method,
            Uri.parse(
              'http://localhost/bookmarkEntry.ts?bookmarkId=b-1',
            ),
          ),
        );

        expect(response.statusCode, 307, reason: 'method=$method');
        expect(
          response.headers['location'],
          'http://provider.example/live.ts',
          reason: 'method=$method',
        );
      }
    });

    test('rejectsUnsupportedEntryMethodWithGetAndHeadAllowance', () {
      final handler = _handler();
      final response = handler.call(
        Request('POST', Uri.parse('http://localhost/bookmarkEntry.ts')),
      );

      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET, HEAD');
    });

    test('returns404ForMissingOrUnknownBookmarkWithoutBody', () async {
      final handler = _handler();
      for (final target in [
        'http://localhost/bookmarkEntry.ts',
        'http://localhost/bookmarkEntry.ts?bookmarkId=missing',
      ]) {
        final response = handler.call(Request('GET', Uri.parse(target)));
        expect(response.statusCode, 404, reason: target);
        expect(await _readUtf8Body(response), isEmpty, reason: target);
      }
    });

    test('returnsJavaErrorTextForUnresolvableBookmark', () async {
      final handler = _handler(
        bookmarkEntry: PublishedM3u8BookmarkEntryHandler(
          findBookmark: (_) => _publishedBookmark('', storedCommand: ''),
          globalResolutionEnabled: (_) => false,
          resolveMasterPlaylist: (_) => null,
        ),
      );
      final response = handler.call(
        Request(
          'GET',
          Uri.parse('http://localhost/bookmarkEntry.ts?bookmarkId=b-1'),
        ),
      );

      expect(response.statusCode, 502);
      expect(response.headers['content-type'], 'text/plain; charset=utf-8');
      expect(response.headers['access-control-allow-origin'], '*');
      expect(
        await _readUtf8Body(response),
        'Unable to resolve bookmark playback.',
      );
    });

    test('servesBookmarkPlaylistThroughLoopbackHttp', () async {
      final server = await shelf_io.serve(
        _handler().call,
        InternetAddress.loopbackIPv4,
        0,
        poweredByHeader: null,
      );
      addTearDown(() => server.close(force: true));
      final client = http.Client();
      addTearDown(client.close);

      final response = await client.get(
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
        ).replace(path: '/bookmarks.m3u8'),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'vnd.apple.mpegurl');
      expect(
        utf8.decode(response.bodyBytes),
        contains('http://127.0.0.1:${server.port}/bookmarkEntry.ts?bookmarkId=b-1'),
      );
    });

    test('returnsNotFoundForOtherPaths', () {
      final response = _handler().call(
        Request('GET', Uri.parse('http://localhost/bookmarks')),
      );
      expect(response.statusCode, 404);
    });
  });
}

PublishedM3u8ShelfHandler _handler({
  void Function()? onCategories,
  PublishedM3u8BookmarkEntryHandler? bookmarkEntry,
}) => PublishedM3u8ShelfHandler(
  bookmarkPlaylist: const BookmarkM3u8HttpHandler(),
  getCategories: () {
    onCategories?.call();
    return const [BookmarkM3u8Category(id: 'cat-1', name: 'Drama')];
  },
  getBookmarks: () => const [
    BookmarkM3u8Item(
      databaseId: 'b-1',
      categoryId: 'cat-1',
      categoryName: 'Drama',
      channelName: 'Episode One',
    ),
  ],
  bookmarkEntry: bookmarkEntry ??
      PublishedM3u8BookmarkEntryHandler(
        findBookmark: (id) => id == 'b-1' ? _publishedBookmark(id) : null,
        globalResolutionEnabled: (_) => false,
        resolveMasterPlaylist: (_) => null,
      ),
);

PublishedM3u8Bookmark _publishedBookmark(
  String id, {
  String storedCommand = 'http://provider.example/live.ts',
}) => PublishedM3u8Bookmark(
  databaseId: id,
  accountId: 'account-1',
  accountName: 'Account One',
  categoryTitle: 'Drama',
  channelName: 'Episode One',
  storedCommand: storedCommand,
);

Future<String> _readUtf8Body(Response response) async => utf8.decode(
  await response.read().expand((chunk) => chunk).toList(),
);
