import 'package:desktop_flutter/api/uiptv_api_client.dart';
import 'package:desktop_flutter/player/desktop_bookmark_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('visible playable bookmarks preserve order for channel navigation', () {
    final queue = DesktopBookmarkQueue.forPlayback(
      bookmarks: [
        _bookmark('recent:1'),
        _bookmark('recent:unavailable', playable: false),
        _bookmark('recent:2'),
      ],
      currentBookmarkDbId: 'recent:1',
    );

    expect(queue.map((bookmark) => bookmark.dbId), ['recent:1', 'recent:2']);
  });

  test('navigation queue requires a playable current item and a neighbor', () {
    final bookmarks = [
      _bookmark('recent:1'),
      _bookmark('recent:unavailable', playable: false),
    ];

    expect(
      DesktopBookmarkQueue.forPlayback(
        bookmarks: bookmarks,
        currentBookmarkDbId: 'recent:unavailable',
      ),
      isEmpty,
    );
    expect(
      DesktopBookmarkQueue.forPlayback(
        bookmarks: bookmarks,
        currentBookmarkDbId: 'recent:1',
      ),
      isEmpty,
    );
  });
}

UiptvBookmarkSummary _bookmark(String dbId, {bool playable = true}) =>
    UiptvBookmarkSummary(
      dbId: dbId,
      categoryId: '',
      channelName: dbId,
      categoryTitle: '',
      accountName: '',
      logo: '',
      playable: playable,
    );
