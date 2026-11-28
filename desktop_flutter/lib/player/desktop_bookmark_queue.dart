import '../api/uiptv_api_client.dart';

class DesktopBookmarkQueue {
  static List<UiptvBookmarkSummary> forPlayback({
    required Iterable<UiptvBookmarkSummary> bookmarks,
    required String currentBookmarkDbId,
  }) {
    final playable = bookmarks
        .where((bookmark) => bookmark.playable)
        .toList(growable: false);
    final currentIndex = playable.indexWhere(
      (bookmark) => bookmark.dbId == currentBookmarkDbId,
    );
    if (playable.length < 2 || currentIndex < 0) return const [];
    return List.unmodifiable(playable);
  }
}
