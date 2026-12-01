import 'package:desktop_flutter/backend/bookmark_m3u8_http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpM3u8BookmarkPlayListServerTest', () {
    test('handle_buildsPlaylistUsingMiscForUncategorizedBookmarksAndCategoryTabsInBookmarkOrder', () {
      const movies = BookmarkM3u8Category(id: 'movies-id', name: 'Movies');
      const kids = BookmarkM3u8Category(id: 'kids-id', name: 'Kids');
      const movie = BookmarkM3u8Item(
        databaseId: 'bookmark-1',
        categoryId: 'movies-id',
        categoryName: 'Movies',
        channelName: 'Channel One',
      );
      const child = BookmarkM3u8Item(
        databaseId: 'bookmark-2',
        categoryId: 'kids-id',
        categoryName: 'Kids',
        channelName: 'Channel Two',
      );
      const uncategorized = BookmarkM3u8Item(
        databaseId: 'bookmark-3',
        categoryId: null,
        categoryName: '',
        channelName: 'Channel Three',
      );

      final response = const BookmarkM3u8HttpHandler().handle(
        host: 'localhost:9000',
        categories: const [movies, kids],
        bookmarks: const [movie, child, uncategorized],
      );

      expect(response.statusCode, 200);
      final body = response.body;
      final firstIndex = body.indexOf('#EXTM3U');
      expect(firstIndex, greaterThanOrEqualTo(0));
      expect(body.indexOf('#EXTM3U', firstIndex + 1), -1);
      for (final bookmark in [movie, child, uncategorized]) {
        expect(body, contains(bookmark.databaseId));
        expect(
          body,
          contains(
            'http://localhost:9000/bookmarkEntry.ts?bookmarkId=${bookmark.databaseId}',
          ),
        );
      }
      expect(response.contentType, contains('vnd.apple.mpegurl'));

      String extinf(BookmarkM3u8Item item, String group) =>
          '#EXTINF:-1 tvg-id="${item.databaseId}" '
          'tvg-name="${item.channelName}" group-title="$group",'
          '${item.channelName}';
      final misc = extinf(
        uncategorized,
        BookmarkM3u8HttpHandler.miscGroupTitle,
      );
      final moviesEntry = extinf(movie, 'Movies');
      final kidsEntry = extinf(child, 'Kids');
      expect(body, contains(misc));
      expect(body, contains(moviesEntry));
      expect(body, contains(kidsEntry));
      expect(body, isNot(contains('group-title="All"')));
      expect(body, isNot(contains(extinf(movie, 'Misc'))));
      expect(body, isNot(contains(extinf(child, 'Misc'))));
      expect(body.indexOf(misc), lessThan(body.indexOf(moviesEntry)));
      expect(body.indexOf(kidsEntry), greaterThan(body.indexOf(moviesEntry)));
    });

    test('handle_escapesQuotedAttributeValues', () {
      const category = BookmarkM3u8Category(id: 'kids-id', name: 'Kids "HD"');
      const bookmark = BookmarkM3u8Item(
        databaseId: 'bookmark-4',
        categoryId: 'kids-id',
        categoryName: 'Kids "HD"',
        channelName: 'Channel "One"',
      );

      final response = const BookmarkM3u8HttpHandler().handle(
        host: 'localhost:9000',
        categories: const [category],
        bookmarks: const [bookmark],
      );

      expect(response.body, contains('tvg-name="Channel \'One\'"'));
      expect(response.body, contains('group-title="Kids \'HD\'"'));
      expect(response.body, contains(',Channel "One"'));
    });
  });
}
