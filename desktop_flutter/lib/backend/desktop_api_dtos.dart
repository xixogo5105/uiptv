import 'catalogue_models.dart';

class DesktopApiDtos {
  const DesktopApiDtos();

  Map<String, Object?> channel(CatalogueChannel row, {String? playbackId}) {
    final dto = <String, Object?>{
      'dbId': row.dbId ?? '',
      'name': row.name,
      'number': row.number ?? '',
      'logo': row.logo ?? '',
      'description': row.description ?? '',
      'watched': row.watched,
      'hd': row.hd,
      'status': row.status,
      'playable': (row.command ?? '').trim().isNotEmpty,
      'bookmarkId': '',
      'isBookmarked': false,
      'watchingNow': false,
    };
    if (playbackId != null && playbackId.trim().isNotEmpty) {
      dto['playbackId'] = playbackId;
    }
    return dto;
  }

  Map<String, Object?> bookmark(PlaybackBookmark row) => {
    'dbId': row.dbId ?? '',
    'categoryId': row.categoryId ?? '',
    'channelName': row.channelName ?? '',
    'categoryTitle': row.categoryName ?? '',
    'accountName': row.accountName ?? '',
    'logo': row.logo ?? '',
    'isBookmarked': !(row.dbId ?? '').startsWith('recent:'),
    'playable': (row.command ?? '').trim().isNotEmpty,
    'mode': row.mode,
  };

  Map<String, Object?> watchingEpisode(
    CatalogueChannel episode,
    String playbackId,
  ) {
    var episodeNumber = episode.episodeNumber ?? '';
    if (episodeNumber.trim().isEmpty) {
      final match = RegExp(
        r'(?:s\d{1,2}\s*e|\b\d{1,2}x|episode\s*)(\d{1,3})',
        caseSensitive: false,
      ).firstMatch(episode.name);
      episodeNumber = match?.group(1) ?? '';
    }
    return {
      'title': episode.name,
      'watched': episode.watched,
      'season': episode.season ?? '',
      'episodeNum': episodeNumber,
      'image': episode.logo ?? '',
      'description': episode.description ?? '',
      'rating': episode.rating ?? '',
      'releaseDate': episode.releaseDate ?? '',
      'playbackId': playbackId,
    };
  }
}
