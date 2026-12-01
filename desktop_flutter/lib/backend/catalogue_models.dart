import 'dart:convert';

import 'account_media_context.dart';
import 'epg_time_parser.dart';

typedef CatalogueCategory = ({
  String? dbId,
  String? accountId,
  String? accountType,
  String? categoryId,
  String? title,
  String? alias,
  String? extraJson,
  bool activeSub,
  int censored,
});

typedef PlaybackMetadata = ({
  String? drmType,
  String? drmLicenseUrl,
  String? clearKeysJson,
  String? inputStreamAddon,
  String? manifestType,
});

class CatalogueChannel {
  CatalogueChannel({
    required this.channelId,
    this.dbId,
    this.categoryId,
    this.extraJson,
    this.season,
    this.episodeNumber,
    required this.name,
    this.description,
    this.rating,
    this.releaseDate,
    this.number,
    this.command,
    this.logo,
    this.censored = 0,
    this.status = 1,
    this.hd = 1,
    this.watched = false,
    this.playbackMetadata,
  }) : _clearKeysJson = playbackMetadata?.clearKeysJson;

  final String channelId;
  final String? dbId;
  final String? categoryId;
  final String? extraJson;
  final String? season;
  final String? episodeNumber;
  String name;
  final String? description;
  final String? rating;
  final String? releaseDate;
  final String? number;
  final String? command;
  final String? logo;
  final int censored;
  final int status;
  final int hd;
  final bool watched;
  EpgProgramme? epgNow;
  EpgProgramme? epgNext;
  final PlaybackMetadata? playbackMetadata;
  String? _clearKeysJson;

  String? get clearKeysJson => _clearKeysJson;

  void setClearKeys(Map<String, String> keys) {
    _clearKeysJson = keys.isEmpty ? null : jsonEncode(keys);
  }

  int get compareSeason => _compareNamePart(0);

  int get compareEpisode => _compareNamePart(1);

  int _compareNamePart(int index) {
    final parts = name.split('-');
    if (index >= parts.length) return 0;
    final value = parts[index]
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('season', '')
        .replaceAll('episode', '')
        .replaceAll('-', '');
    return int.tryParse(value) ?? 0;
  }

  String toJson() => jsonEncode({
    'dbId': dbId,
    'channelId': channelId,
    'categoryId': categoryId,
    'name': name,
    'number': number,
    'cmd': command,
    'logo': logo,
    'description': description,
    'season': season,
    'episodeNum': episodeNumber,
    'extraJson': extraJson,
    'censored': censored,
    'status': status,
    'hd': hd,
    'watched': watched ? '1' : '0',
    'drmType': playbackMetadata?.drmType,
    'drmLicenseUrl': playbackMetadata?.drmLicenseUrl,
    'clearKeysJson': clearKeysJson,
    'inputstreamaddon': playbackMetadata?.inputStreamAddon,
    'manifestType': playbackMetadata?.manifestType,
  });

  @override
  String toString() =>
      'CatalogueChannel(channelId=$channelId, name=$name, number=$number)';
}

typedef EpisodeInfo = ({
  String? movieImage,
  String? tmdbId,
  String? plot,
  String? durationSeconds,
  String? duration,
  String? rating,
});

typedef CatalogueEpisode = ({
  String id,
  String episodeNumber,
  String title,
  String command,
  EpisodeInfo info,
});

class CatalogueModelReader {
  const CatalogueModelReader();

  CatalogueCategory? categoryFromJson(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map) return null;
      return (
        dbId: _safeString(value['dbId']),
        accountId: _safeString(value['accountId']),
        accountType: _safeString(value['accountType']),
        categoryId: _safeString(value['categoryId']),
        title: _safeString(value['title']),
        alias: _safeString(value['alias']),
        extraJson: _safeString(value['extraJson']),
        activeSub: _booleanValue(value['activeSub']),
        censored: _integerValue(value['censored']),
      );
    } catch (_) {
      return null;
    }
  }

  CatalogueChannel? channelFromJson(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map) return null;
      final drm = (
        drmType: _safeString(value['drmType']),
        drmLicenseUrl: _safeString(value['drmLicenseUrl']),
        clearKeysJson: _safeString(value['clearKeysJson']),
        inputStreamAddon: _safeString(value['inputstreamaddon']),
        manifestType: _safeString(value['manifestType']),
      );
      return CatalogueChannel(
        dbId: _safeString(value['dbId']),
        channelId: _safeString(value['channelId']) ?? '',
        categoryId: _safeString(value['categoryId']),
        name: _safeString(value['name']) ?? '',
        number: _safeString(value['number']),
        command: _safeString(value['cmd']),
        logo: _safeString(value['logo']),
        description: _safeString(value['description']),
        season: _safeString(value['season']),
        episodeNumber: _safeString(value['episodeNum']),
        extraJson: _safeString(value['extraJson']),
        censored: _integerValue(value['censored']),
        status: _integerValue(value['status']),
        hd: _integerValue(value['hd']),
        watched: _booleanValue(value['watched']),
        playbackMetadata: drm,
      ).._clearKeysJson = drm.clearKeysJson;
    } catch (_) {
      return null;
    }
  }

  CatalogueEpisode episodeFromProvider(
    Account account,
    Map<String, Object?> source,
  ) {
    final id = _safeString(source['id']) ?? '';
    final extension = _safeString(source['container_extension']) ?? '';
    final infoSource = source['info'] is Map
        ? Map<Object?, Object?>.from(source['info']! as Map)
        : const <Object?, Object?>{};
    final info = _episodeInfo(infoSource);
    final resolvedInfo = _withArtworkFallback(info, source);
    final settings = account.providerSettings;
    final base = _safeString(settings['m3u8Path']) ?? '';
    final username = Uri.encodeComponent(_safeString(settings['username']) ?? '');
    final password = Uri.encodeComponent(_safeString(settings['password']) ?? '');
    final command = switch (account.action) {
      AccountAction.vod =>
        '$base${base.endsWith('/') || base.isEmpty ? '' : '/'}movie/$username/$password/$id.$extension',
      AccountAction.series =>
        '$base${base.endsWith('/') || base.isEmpty ? '' : '/'}series/$username/$password/$id.$extension',
      AccountAction.itv =>
        '$base${base.endsWith('/') || base.isEmpty ? '' : '/'}$username/$password/$id',
    };
    return (
      id: id,
      episodeNumber: _safeString(source['episode_num']) ?? '',
      title: _safeString(source['title']) ?? '',
      command: command,
      info: resolvedInfo,
    );
  }

  CatalogueEpisode? episodeFromJson(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map) return null;
      final infoSource = value['info'] is Map
          ? Map<Object?, Object?>.from(value['info']! as Map)
          : const <Object?, Object?>{};
      final info = _withArtworkFallback(_episodeInfo(infoSource), value);
      return (
        id: _safeString(value['id']) ?? '',
        episodeNumber: _safeString(value['episodeNum']) ?? '',
        title: _safeString(value['title']) ?? '',
        command: _safeString(value['cmd']) ?? '',
        info: info,
      );
    } catch (_) {
      return null;
    }
  }

  EpisodeInfo _episodeInfo(Map<Object?, Object?> value) => (
    movieImage: _firstNonBlank(value, const [
      'movieImage', 'movie_image', 'thumbnail', 'still_path', 'cover_big',
      'cover', 'screenshot_uri', 'stream_icon', 'image', 'poster',
    ]),
    tmdbId: _firstNonBlank(value, const ['tmdb_id', 'tmdb', 'imdb_id']),
    plot: _firstNonBlank(value, const ['plot', 'overview', 'description']),
    durationSeconds: _firstNonBlank(value, const [
      'duration_secs', 'durationSeconds',
    ]),
    duration: _firstNonBlank(value, const ['duration', 'runtime']),
    rating: _firstNonBlank(value, const ['rating', 'rating_imdb', 'imdb_rating']),
  );

  EpisodeInfo _withArtworkFallback(
    EpisodeInfo info,
    Map<Object?, Object?> root,
  ) {
    if (_isBlankLike(info.movieImage)) {
      return (
      movieImage: _firstNonBlank(root, const [
        'movie_image', 'thumbnail', 'still_path', 'cover_big', 'cover',
        'screenshot_uri', 'stream_icon', 'image', 'poster',
      ]),
      tmdbId: info.tmdbId,
      plot: info.plot,
      durationSeconds: info.durationSeconds,
      duration: info.duration,
      rating: info.rating,
    );
    }
    return info;
  }

  String? _firstNonBlank(Map<Object?, Object?> values, List<String> keys) {
    for (final key in keys) {
      final value = _safeString(values[key]);
      if (!_isBlankLike(value)) return value!.trim();
    }
    return null;
  }

  bool _isBlankLike(String? value) {
    final normalized = value?.trim().toLowerCase();
    return normalized == null ||
        normalized.isEmpty ||
        normalized == 'null' ||
        normalized == 'n/a';
  }
}

class PlaybackBookmark {
  PlaybackBookmark({
    this.playbackMetadata,
    this.dbId,
    this.accountName,
    this.categoryName,
    this.channelId,
    this.channelName,
    this.command,
    this.portalUrl,
    this.categoryId,
    this.storedLogo,
    this.channelJson,
    this.mode = 'itv',
  });

  final String? dbId;
  final String? accountName;
  final String? categoryName;
  final String? channelId;
  final String? channelName;
  final String? command;
  final String? portalUrl;
  final String? categoryId;
  final String? channelJson;
  final String mode;

  String? storedLogo;
  String? get logo => storedLogo;

  PlaybackMetadata? playbackMetadata;

  void setFromChannel(CatalogueChannel channel) {
    storedLogo = channel.logo;
    playbackMetadata = (
      drmType: channel.playbackMetadata?.drmType,
      drmLicenseUrl: channel.playbackMetadata?.drmLicenseUrl,
      clearKeysJson: channel.clearKeysJson,
      inputStreamAddon: channel.playbackMetadata?.inputStreamAddon,
      manifestType: channel.playbackMetadata?.manifestType,
    );
  }
}

class PlayerResponse {
  PlayerResponse(this.url);

  final String url;
  Account? _account;
  CatalogueChannel? _channel;
  PlaybackMetadata _playbackMetadata = (
    drmType: null,
    drmLicenseUrl: null,
    clearKeysJson: null,
    inputStreamAddon: null,
    manifestType: null,
  );

  Account? get account => _account;

  CatalogueChannel? get channel => _channel;

  PlaybackMetadata get playbackMetadata => _playbackMetadata;

  void setFromChannel(CatalogueChannel? channel, Account account) {
    _channel = channel;
    if (channel == null) {
      _clearDrmMetadata();
      return;
    }
    _account = account;
    final metadata = channel.playbackMetadata;
    _playbackMetadata = (
      drmType: metadata?.drmType,
      drmLicenseUrl: metadata?.drmLicenseUrl,
      clearKeysJson: channel.clearKeysJson,
      inputStreamAddon: metadata?.inputStreamAddon,
      manifestType: metadata?.manifestType,
    );
  }

  void setFromBookmark(PlaybackBookmark? bookmark, Account account) {
    if (bookmark == null) {
      _clearDrmMetadata();
      return;
    }
    _account = account;
    final metadata = bookmark.playbackMetadata;
    _playbackMetadata = (
      drmType: metadata?.drmType,
      drmLicenseUrl: metadata?.drmLicenseUrl,
      clearKeysJson: metadata?.clearKeysJson,
      inputStreamAddon: metadata?.inputStreamAddon,
      manifestType: metadata?.manifestType,
    );
  }

  void _clearDrmMetadata() {
    _playbackMetadata = (
      drmType: null,
      drmLicenseUrl: null,
      clearKeysJson: null,
      inputStreamAddon: null,
      manifestType: null,
    );
  }
}

String? _safeString(Object? value) => value == null ? null : '$value';

bool _booleanValue(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';

int _integerValue(Object? value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
