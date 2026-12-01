import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'catalogue_models.dart';

const _playbackSelectionTtl = Duration(minutes: 15);
const _maxPlaybackSelections = 2000;
final _random = Random.secure();
final LinkedHashMap<String, _PlaybackSelection> _playbackSelections =
    LinkedHashMap<String, _PlaybackSelection>();
final LinkedHashMap<String, WatchingNowPlaybackSelection>
_watchingNowSelections = LinkedHashMap<String, WatchingNowPlaybackSelection>();

class DesktopPlaybackSelectionStore {
  const DesktopPlaybackSelectionStore();

  String register(
    String accountDbId,
    String categoryDbId,
    CatalogueChannel channel,
  ) {
    _purgeSelections();
    while (_playbackSelections.length >= _maxPlaybackSelections) {
      _playbackSelections.remove(_playbackSelections.keys.first);
    }
    final id = _randomUuid();
    _playbackSelections[id] = _PlaybackSelection(
      accountDbId,
      categoryDbId,
      channel,
      DateTime.now().add(_playbackSelectionTtl),
    );
    return id;
  }

  CatalogueChannel? resolve(
    String selectionId,
    String accountDbId,
    String categoryDbId,
  ) {
    _purgeSelections();
    final selection = _playbackSelections[selectionId];
    if (selection == null ||
        selection.accountDbId != accountDbId ||
        selection.categoryDbId != categoryDbId) {
      return null;
    }
    return selection.channel;
  }
}

typedef WatchingNowSeriesReference = ({
  String accountId,
  String accountName,
  String accountType,
  String categoryId,
  String categoryDbId,
  String seriesId,
  String episodeId,
  String episodeName,
  String season,
  String episodeNumber,
  int episodeNum,
  String seriesTitle,
  String seriesPoster,
  int updatedAt,
});

typedef WatchingNowPlaybackSelection = ({
  String accountId,
  String categoryId,
  String categoryDbId,
  String seriesId,
  String episodeId,
  String season,
  int episodeNum,
  CatalogueChannel? channel,
  String mode,
  String seriesTitle,
  String seriesPoster,
});

class DesktopWatchingNowPlaybackStore {
  const DesktopWatchingNowPlaybackStore();

  String registerSeries(WatchingNowSeriesReference row) => _registerSeries(row);

  String registerVod({
    required String accountId,
    required String categoryId,
    required String categoryDbId,
    required CatalogueChannel channel,
  }) => _registerVod(
    accountId: accountId,
    categoryId: categoryId,
    categoryDbId: categoryDbId,
    channel: channel,
  );

  WatchingNowPlaybackSelection? resolve(String selectionId) =>
      _resolveWatchingNow(selectionId);

  String registerEpisode(
    WatchingNowPlaybackSelection? series,
    CatalogueChannel? episode,
  ) => _registerEpisode(series, episode);
}

String _registerSeries(WatchingNowSeriesReference row) {
  if (row.episodeId.trim().isEmpty) return '';
  final selection = (
    accountId: row.accountId,
    categoryId: row.categoryId,
    categoryDbId: row.categoryDbId,
    seriesId: row.seriesId,
    episodeId: row.episodeId,
    season: row.season,
    episodeNum: row.episodeNum,
    channel: null,
    mode: 'series',
    seriesTitle: row.seriesTitle,
    seriesPoster: row.seriesPoster,
  );
  return _registerSeriesSelection(selection);
}

String _registerVod({
  required String accountId,
  required String categoryId,
  required String categoryDbId,
  required CatalogueChannel channel,
}) {
  if (channel.channelId.trim().isEmpty) return '';
  return _registerSeriesSelection((
    accountId: accountId,
    categoryId: categoryId,
    categoryDbId: categoryDbId,
    seriesId: '',
    episodeId: channel.channelId,
    season: '',
    episodeNum: 0,
    channel: channel,
    mode: 'vod',
    seriesTitle: channel.name,
    seriesPoster: channel.logo ?? '',
  ));
}

WatchingNowPlaybackSelection? _resolveWatchingNow(String selectionId) {
  _purgeSelections();
  return _watchingNowSelections[selectionId];
}

String _registerEpisode(
  WatchingNowPlaybackSelection? series,
  CatalogueChannel? episode,
) {
  if (series == null ||
      series.mode != 'series' ||
      episode == null ||
      episode.channelId.trim().isEmpty) {
    return '';
  }
  final selection = (
    accountId: series.accountId,
    categoryId: series.categoryId,
    categoryDbId: series.categoryDbId,
    seriesId: series.seriesId,
    episodeId: episode.channelId,
    season: episode.season ?? '',
    episodeNum: int.tryParse(episode.episodeNumber ?? '') ?? 0,
    channel: episode,
    mode: 'series',
    seriesTitle: series.seriesTitle,
    seriesPoster: series.seriesPoster,
  );
  return _registerSeriesSelection(selection);
}

String _registerSeriesSelection(WatchingNowPlaybackSelection selection) {
  final identity = jsonEncode([
    selection.accountId,
    selection.categoryId,
    selection.categoryDbId,
    selection.mode,
    selection.seriesId,
    selection.episodeId,
    selection.season,
    selection.channel != null,
  ]);
  final id = _nameUuid(utf8.encode(identity));
  _watchingNowSelections[id] = selection;
  return id;
}

void _purgeSelections() {
  final now = DateTime.now();
  _playbackSelections.removeWhere(
    (_, selection) => !selection.expiresAt.isAfter(now),
  );
}

String _randomUuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  return _uuidString(bytes);
}

String _nameUuid(List<int> bytes) {
  final digest = md5.convert(bytes).bytes.toList();
  digest[6] = (digest[6] & 0x0f) | 0x30;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  return _uuidString(digest);
}

String _uuidString(List<int> bytes) {
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class _PlaybackSelection {
  const _PlaybackSelection(
    this.accountDbId,
    this.categoryDbId,
    this.channel,
    this.expiresAt,
  );

  final String accountDbId;
  final String categoryDbId;
  final CatalogueChannel channel;
  final DateTime expiresAt;
}
