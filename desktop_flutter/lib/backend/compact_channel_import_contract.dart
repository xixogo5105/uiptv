import 'dart:convert';

class ImportedChannel {
  const ImportedChannel({
    required this.channelId,
    required this.name,
    required this.categoryId,
    required this.command,
    required this.alternateCommands,
    required this.logo,
    required this.extraJson,
  });

  final String channelId;
  final String name;
  final String categoryId;
  final String command;
  final List<String> alternateCommands;
  final String logo;
  final String extraJson;
}

class VodMetadata {
  const VodMetadata({required this.plot});
  final String plot;
}

class CompactChannelImportContract {
  const CompactChannelImportContract();

  static final Map<(String, String), List<ImportedChannel>> _cache = {};

  ImportedChannel parseLiveChannel(Map<String, Object?> json) => ImportedChannel(
    channelId: _value(json['id']),
    name: _value(json['name']),
    categoryId: _value(json['tv_genre_id']),
    command: _value(json['cmd']),
    alternateCommands: [
      _value(json['cmd_1']),
      _value(json['cmd_2']),
      _value(json['cmd_3']),
    ],
    logo: _value(json['logo']),
    extraJson: _compactMetadata(json),
  );

  void saveChannels({required String accountId, required String categoryId, required List<ImportedChannel> channels}) {
    final account = accountId.trim();
    final category = categoryId.trim();
    if (account.isEmpty || category.isEmpty) return;
    _cache[(account, category)] = List<ImportedChannel>.unmodifiable(channels);
  }

  List<ImportedChannel> channelsForCategory(String categoryId) =>
      _cache.entries.where((entry) => entry.key.$2 == categoryId.trim()).expand((entry) => entry.value).toList();

  int channelCountForAccount(String accountId) =>
      _cache.entries.where((entry) => entry.key.$1 == accountId.trim()).fold(0, (count, entry) => count + entry.value.length);

  void clearCache(String accountId) => _cache.removeWhere((key, _) => key.$1 == accountId.trim());

  List<ImportedChannel> parseVodChannels(String action, Map<String, Object?> json) => _parseVodChannels(action, json);

  VodMetadata resolveVodMetadata(ImportedChannel channel) {
    try {
      final decoded = jsonDecode(channel.extraJson);
      if (decoded is Map) return VodMetadata(plot: _firstNonBlank([decoded['plot'], decoded['description']]));
    } catch (_) {}
    return const VodMetadata(plot: '');
  }

  ImportedChannel parseXtremeCatalogueRow(Map<String, Object?> json) =>
      ImportedChannel(
        channelId: _value(json['stream_id']),
        name: _value(json['name']),
        categoryId: _value(json['category_id']),
        command: _xtremeCommand(json),
        alternateCommands: const [],
        logo: _firstNonBlank([json['stream_icon'], json['cover'], json['cover_big']]),
        extraJson: _compactMetadata(json),
      );

  List<ImportedChannel> _parseVodChannels(String action, Map<String, Object?> json) {
    final id = _value(json['id']);
    final name = _firstNonBlank([json['name'], json['o_name']]);
    final categoryId = _value(json['tv_genre_id']);
    final command = _value(json['cmd']);
    final logo = _firstNonBlank([json['screenshot_uri'], json['stream_icon'], json['cover'], json['movie_image']]);
    if (action == 'series' && json['series'] is List) {
      return (json['series'] as List).map((episodeId) => ImportedChannel(
        channelId: _value(episodeId),
        name: '$name - Episode ${_value(episodeId)}',
        categoryId: categoryId,
        command: command,
        alternateCommands: const [],
        logo: logo,
        extraJson: _compactMetadata(json),
      )).toList();
    }
    return [ImportedChannel(
      channelId: id,
      name: name,
      categoryId: categoryId,
      command: command,
      alternateCommands: const [],
      logo: logo,
      extraJson: _compactMetadata(json),
    )];
  }

  String _compactMetadata(Map<String, Object?> json) {
    const allowed = {
      'xmltv_id', 'epg_id', 'tvg-id', 'epg_channel_id', 'name', 'o_name',
      'description', 'plot', 'overview', 'releaseDate', 'release_date',
      'released', 'year', 'rating_imdb', 'rating', 'duration', 'runtime',
      'time', 'genre', 'imdbUrl', 'stream_icon', 'cover_big', 'cover',
      'screenshot_uri', 'movie_image', 'thumbnail', 'still_path', 'image',
      'poster', 'category', 'category_name', 'genre_name', 'tv_genre',
    };
    final compact = <String, Object?>{};
    for (final key in allowed) {
      final value = json[key];
      if (value is String || value is num || value is bool) compact[key] = value;
    }
    if (json['m3u'] is Map) compact['m3u'] = json['m3u'];
    return jsonEncode(compact);
  }

  String _xtremeCommand(Map<String, Object?> json) {
    final id = _value(json['stream_id']);
    if (id.isEmpty) return '';
    final extension = _firstNonBlank([json['container_extension']]);
    return 'http://example.test/live/$id.${extension.isEmpty ? 'ts' : extension}';
  }

  String _firstNonBlank(Iterable<Object?> values) {
    for (final value in values) {
      final text = _value(value).trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  String _value(Object? value) => value == null ? '' : '$value';
}
