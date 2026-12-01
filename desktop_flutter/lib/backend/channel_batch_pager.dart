typedef ChannelPageProgress = ({
  int fetchedItems,
  int totalItems,
  int pageNumber,
  int pageCount,
});

/// Reads a cached catalogue in bounded pages and reports each emitted batch.
class ChannelBatchPager<T> {
  const ChannelBatchPager();

  List<T> read({
    required int pageSize,
    required int totalItems,
    required List<T> Function(int offset, int limit) fetchPage,
    required void Function(List<T> batch) onBatch,
    required void Function(ChannelPageProgress progress) onProgress,
    bool Function()? isCancelled,
  }) {
    if (pageSize <= 0) throw ArgumentError.value(pageSize, 'pageSize');
    if (totalItems <= 0) return const [];
    final result = <T>[];
    final pageCount = (totalItems / pageSize).ceil();
    var offset = 0;
    var pageNumber = 0;
    while (offset < totalItems) {
      final page = fetchPage(offset, pageSize);
      if (page.isEmpty) break;
      pageNumber++;
      final batch = List<T>.unmodifiable(page);
      result.addAll(page);
      offset += page.length;
      onBatch(batch);
      onProgress((
        fetchedItems: offset,
        totalItems: totalItems,
        pageNumber: pageNumber,
        pageCount: pageCount,
      ));
      if (isCancelled?.call() ?? false) break;
      if (page.length < pageSize) break;
    }
    return List.unmodifiable(result);
  }
}
