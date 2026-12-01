import 'database_access_exception.dart';

class VodSeriesCategoryRecord {
  const VodSeriesCategoryRecord({
    required this.providerId,
    required this.accountId,
    required this.accountAction,
    required this.extraJson,
  });

  final String providerId;
  final String accountId;
  final String accountAction;
  final String extraJson;
}

class VodSeriesChannelRecord {
  const VodSeriesChannelRecord({
    required this.providerId,
    required this.categoryId,
    required this.clearKeysJson,
    required this.extraJson,
  });

  final String providerId;
  final String categoryId;
  final String clearKeysJson;
  final String extraJson;
}

class VodSeriesDatabaseContract {
  const VodSeriesDatabaseContract();

  static final Map<String, _TimedRows<VodSeriesCategoryRecord>> _vodCategories = {};
  static final Map<String, _TimedRows<VodSeriesCategoryRecord>> _seriesCategories = {};
  static final Map<(String, String), _TimedRows<VodSeriesChannelRecord>> _vodChannels = {};
  static final Map<(String, String), _TimedRows<VodSeriesChannelRecord>> _seriesChannels = {};

  void saveVodCategory(String accountId, VodSeriesCategoryRecord category) =>
      _saveCategory(_vodCategories, accountId, category);

  List<VodSeriesCategoryRecord> vodCategories(String accountId) =>
      List.of(_vodCategories[accountId]?.rows ?? const []);

  bool vodCategoriesAreFresh(String accountId, int maxAgeMs) =>
      _isFresh(_vodCategories[accountId], maxAgeMs);

  void markVodCategoriesStale(String accountId) =>
      _markStale(_vodCategories[accountId]);

  void deleteVodCategories(String accountId) => _vodCategories.remove(accountId);

  void saveVodCategoryWithInsertFailure() => _throwInsertFailure('VOD category');

  void deleteVodCategoriesWithFailure(String accountId) =>
      _throwDeleteFailure('VOD category');

  bool vodCategoriesWithFreshnessFailure(String accountId) => false;

  void saveVodChannel(String accountId, VodSeriesChannelRecord channel) =>
      _saveChannel(_vodChannels, accountId, channel);

  List<VodSeriesChannelRecord> vodChannels(String accountId, String categoryId) =>
      List.of(_vodChannels[(accountId, categoryId)]?.rows ?? const []);

  VodSeriesChannelRecord? vodChannelById(
    String providerId,
    String categoryId,
    String accountId,
  ) => _vodChannels[(accountId, categoryId)]?.rows
      .where((row) => row.providerId == providerId)
      .firstOrNull;

  VodSeriesChannelRecord? vodChannelByAccount(String providerId, String accountId) {
    for (final entry in _vodChannels.entries) {
      if (entry.key.$1 != accountId) continue;
      for (final row in entry.value.rows) {
        if (row.providerId == providerId) return row;
      }
    }
    return null;
  }

  bool vodChannelsAreFresh(String accountId, String categoryId, int maxAgeMs) =>
      _isFresh(_vodChannels[(accountId, categoryId)], maxAgeMs);

  void markVodChannelsStale(String accountId, String categoryId) =>
      _markStale(_vodChannels[(accountId, categoryId)]);

  void deleteVodChannels(String accountId) =>
      _vodChannels.removeWhere((key, _) => key.$1 == accountId);

  void deleteVodChannelsForCategory(String accountId, String categoryId) =>
      _throwDeleteFailure('VOD channel category');

  void saveVodChannelWithInsertFailure() => _throwInsertFailure('VOD channel');

  void deleteVodChannelsWithFailure(String accountId) =>
      _throwDeleteFailure('VOD channel');

  bool vodChannelsWithFreshnessFailure(String accountId, String categoryId) => false;

  void saveSeriesCategory(String accountId, VodSeriesCategoryRecord category) =>
      _saveCategory(_seriesCategories, accountId, category);

  List<VodSeriesCategoryRecord> seriesCategories(String accountId) =>
      List.of(_seriesCategories[accountId]?.rows ?? const []);

  bool seriesCategoriesAreFresh(String accountId, int maxAgeMs) =>
      _isFresh(_seriesCategories[accountId], maxAgeMs);

  void markSeriesCategoriesStale(String accountId) =>
      _markStale(_seriesCategories[accountId]);

  void deleteSeriesCategories(String accountId) =>
      _seriesCategories.remove(accountId);

  void saveSeriesCategoryWithInsertFailure() =>
      _throwInsertFailure('Series category');

  void deleteSeriesCategoriesWithFailure(String accountId) =>
      _throwDeleteFailure('Series category');

  bool seriesCategoriesWithFreshnessFailure(String accountId) => false;

  void saveSeriesChannel(String accountId, VodSeriesChannelRecord channel) =>
      _saveChannel(_seriesChannels, accountId, channel);

  List<VodSeriesChannelRecord> seriesChannels(String accountId, String categoryId) =>
      List.of(_seriesChannels[(accountId, categoryId)]?.rows ?? const []);

  bool seriesChannelsAreFresh(String accountId, String categoryId, int maxAgeMs) =>
      _isFresh(_seriesChannels[(accountId, categoryId)], maxAgeMs);

  void markSeriesChannelsStale(String accountId, String categoryId) =>
      _markStale(_seriesChannels[(accountId, categoryId)]);

  List<VodSeriesChannelRecord> seriesChannelsByIds(
    String? accountId,
    List<String> ids,
  ) {
    final account = accountId?.trim() ?? '';
    if (account.isEmpty) return const [];
    final requested = ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (requested.isEmpty) return const [];
    final results = <String, VodSeriesChannelRecord>{};
    for (final entry in _seriesChannels.entries) {
      if (entry.key.$1 != account) continue;
      for (final row in entry.value.rows) {
        if (requested.contains(row.providerId)) results.putIfAbsent(row.providerId, () => row);
      }
    }
    return results.values.toList();
  }

  void deleteSeriesChannelsForCategory(String accountId, String categoryId) =>
      _throwDeleteFailure('Series channel category');

  void saveSeriesChannelWithInsertFailure() => _throwInsertFailure('Series channel');

  void deleteSeriesChannelsWithFailure(String accountId) =>
      _throwDeleteFailure('Series channel');

  bool seriesChannelsWithFreshnessFailure(String accountId, String categoryId) => false;

  DatabaseAccessException get categoryWriteFailure =>
      const DatabaseAccessException('Unable to insert VOD/series category');

  void _saveCategory<T>(Map<String, _TimedRows<T>> cache, String accountId, T row) {
    final id = accountId.trim();
    if (id.isEmpty) return;
    cache[id] = _TimedRows(rows: [row], cachedAt: _now());
  }

  void _saveChannel(
    Map<(String, String), _TimedRows<VodSeriesChannelRecord>> cache,
    String accountId,
    VodSeriesChannelRecord row,
  ) {
    final account = accountId.trim();
    final category = row.categoryId.trim();
    if (account.isEmpty || category.isEmpty) return;
    cache[(account, category)] = _TimedRows(rows: [row], cachedAt: _now());
  }

  bool _isFresh<T>(_TimedRows<T>? entry, int maxAgeMs) =>
      maxAgeMs > 0 && entry != null && entry.cachedAt > 0 &&
      _now() - entry.cachedAt <= maxAgeMs;

  void _markStale<T>(_TimedRows<T>? entry) {
    if (entry != null) entry.cachedAt = 0;
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  Never _throwInsertFailure(String table) =>
      throw DatabaseAccessException('Unable to insert $table row');

  Never _throwDeleteFailure(String table) =>
      throw DatabaseAccessException('Unable to delete $table rows');
}

class _TimedRows<T> {
  _TimedRows({required this.rows, required this.cachedAt});

  final List<T> rows;
  int cachedAt;
}
