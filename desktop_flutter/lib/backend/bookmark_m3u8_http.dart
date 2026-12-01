class BookmarkM3u8Category {
  const BookmarkM3u8Category({required this.id, required this.name});

  final String id;
  final String name;
}

class BookmarkM3u8Item {
  const BookmarkM3u8Item({
    required this.databaseId,
    required this.categoryId,
    required this.categoryName,
    required this.channelName,
  });

  final String databaseId;
  final String? categoryId;
  final String categoryName;
  final String channelName;
}

class BookmarkM3u8HttpResponse {
  const BookmarkM3u8HttpResponse({
    required this.statusCode,
    required this.contentType,
    required this.body,
  });

  final int statusCode;
  final String contentType;
  final String body;
}

class BookmarkM3u8HttpHandler {
  static const miscGroupTitle = 'Misc';

  const BookmarkM3u8HttpHandler();

  BookmarkM3u8HttpResponse handle({
    required String host,
    required List<BookmarkM3u8Category> categories,
    required List<BookmarkM3u8Item> bookmarks,
  }) {
    final categoryNames = {
      for (final category in categories) category.id: category.name,
    };
    final buffer = StringBuffer('#EXTM3U\n');
    for (final bookmark in bookmarks) {
      final group = _groupFor(bookmark, categoryNames);
      if (group == null) _appendEntry(buffer, host, bookmark, miscGroupTitle);
    }
    for (final bookmark in bookmarks) {
      final group = _groupFor(bookmark, categoryNames);
      if (group != null) _appendEntry(buffer, host, bookmark, group);
    }
    return BookmarkM3u8HttpResponse(
      statusCode: 200,
      contentType: 'application/vnd.apple.mpegurl',
      body: buffer.toString(),
    );
  }

  String? _groupFor(
    BookmarkM3u8Item bookmark,
    Map<String, String> categoryNames,
  ) {
    final categoryId = bookmark.categoryId;
    if (categoryId == null || categoryId.trim().isEmpty) return null;
    final category = categoryNames[categoryId];
    if (category == null ||
        category.trim().isEmpty ||
        category.toLowerCase() == 'all') {
      return null;
    }
    return category;
  }

  void _appendEntry(
    StringBuffer buffer,
    String host,
    BookmarkM3u8Item bookmark,
    String group,
  ) {
    final title = _sanitizeTitle(bookmark.channelName);
    buffer
      ..write('#EXTINF:-1 tvg-id="${_escape(bookmark.databaseId)}" ')
      ..write('tvg-name="${_escape(title)}" ')
      ..write('group-title="${_escape(group)}",$title\n')
      ..write('http://$host/bookmarkEntry.ts?bookmarkId=${bookmark.databaseId}\n');
  }

  String _escape(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').replaceAll('"', "'");

  String _sanitizeTitle(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
}
