import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'account_media_context.dart';
import 'provider_metadata.dart';

typedef XtremeChannel = ({
  String channelId,
  String? categoryId,
  String name,
  String command,
  String logo,
  String extraJson,
});

typedef XtremeCategory = ({String categoryId, String title, String extraJson});

class CatalogueReadCancelled implements Exception {}

class XtremeCatalogue {
  const XtremeCatalogue();

  static const int _batchSize = 250;

  Future<List<XtremeChannel>> read(
    Stream<String> source,
    Account account, {
    void Function(List<XtremeChannel>)? onBatch,
    bool Function()? isCancelled,
  }) async {
    final channels = <XtremeChannel>[];
    var batch = <XtremeChannel>[];
    await for (final row in _decodeJsonArrayRows(
      _checkCancellation(source, isCancelled),
    )) {
      if (isCancelled?.call() ?? false) throw CatalogueReadCancelled();
      if (row is! Map) {
        throw const FormatException('Expected an Xtream channel object.');
      }
      if (row.containsKey('error')) {
        throw FormatException('Xtream provider error: ${row['error']}');
      }
      final streamId = _value(row['stream_id']);
      final channelId = account.action == AccountAction.series
          ? _value(row['series_id'])
          : streamId;
      final channel = (
        channelId: channelId,
        categoryId: row['category_id'] == null
            ? null
            : _value(row['category_id']),
        name: decodeProviderHtmlEntities(_value(row['name'])) ?? '',
        command: streamUrl(
          account,
          streamId,
          _value(row['container_extension']),
        ),
        logo: _value(row['stream_icon']),
        extraJson: const ChannelExtraJsonCompactor().compactObject(
          Map<String, Object?>.from(row),
        ),
      );
      channels.add(channel);
      if (onBatch != null) {
        batch.add(channel);
        if (batch.length >= _batchSize) {
          onBatch(List.unmodifiable(batch));
          batch = <XtremeChannel>[];
        }
      }
    }
    if (isCancelled?.call() ?? false) throw CatalogueReadCancelled();
    if (onBatch != null && batch.isNotEmpty) onBatch(List.unmodifiable(batch));
    return channels;
  }

  Future<List<String>> categories(Account account, http.Client client) async {
    return [
      for (final category in await categoryRows(account, client)) category.title,
    ];
  }

  Future<List<XtremeCategory>> categoryRows(
    Account account,
    http.Client client,
  ) async {
    final response = await _fetchPlayerApi(
      account,
      client,
      action: _categoryAction(account.action),
    );
    final Object? data = jsonDecode(response.body);
    if (data is! List) throw const FormatException('Expected category array.');
    return [
      for (final row in data)
        if (row is Map)
          (
            categoryId: _value(row['category_id']),
            title: decodeProviderHtmlEntities(_value(row['category_name'])) ?? '',
            extraJson: jsonEncode(row),
          ),
    ];
  }

  Future<List<XtremeChannel>> channels(
    Account account,
    http.Client client, {
    String? categoryId,
    void Function(List<XtremeChannel>)? onBatch,
    bool Function()? isCancelled,
  }) async {
    final params = <String, String>{};
    if (categoryId != null && categoryId.isNotEmpty) {
      params['category_id'] = categoryId;
    }
    final response = await _fetchPlayerApiStream(
      account,
      client,
      action: _channelAction(account.action),
      extraParameters: params,
    );
    return read(
      response.stream.transform(utf8.decoder),
      account,
      onBatch: onBatch,
      isCancelled: isCancelled,
    );
  }

  Future<List<String>> episodes(
    Account account,
    String seriesId,
    http.Client client,
  ) async {
    return [
      for (final row in await episodeRows(account, seriesId, client))
        if ('${row['name'] ?? ''}'.isNotEmpty) '${row['name']}',
    ];
  }

  Future<List<Map<String, Object?>>> episodeRows(
    Account account,
    String seriesId,
    http.Client client,
  ) async {
    final response = await _fetchPlayerApi(
      account,
      client,
      action: 'get_series_info',
      extraParameters: {'series_id': seriesId},
    );
    return parseEpisodeRows(response.body, account);
  }

  Future<Map<String, Object?>> vodInfo(
    Account account,
    String vodId,
    http.Client client,
  ) => _details(account, client, action: 'get_vod_info', idKey: 'vod_id', id: vodId);

  Future<Map<String, Object?>> seriesInfo(
    Account account,
    String seriesId,
    http.Client client,
  ) => _details(
    account,
    client,
    action: 'get_series_info',
    idKey: 'series_id',
    id: seriesId,
  );

  Future<Map<String, Object?>> _details(
    Account account,
    http.Client client, {
    required String action,
    required String idKey,
    required String id,
  }) async {
    final response = await _fetchPlayerApi(
      account,
      client,
      action: action,
      extraParameters: {idKey: id},
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw const FormatException('Expected detail object.');
    return Map<String, Object?>.from(decoded);
  }

  List<Map<String, Object?>> parseEpisodeRows(
    String payload,
    Account account,
  ) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map || decoded['episodes'] is! Map) return const [];
    final rows = <Map<String, Object?>>[];
    final seasons = Map<Object?, Object?>.from(decoded['episodes']! as Map);
    for (final seasonEntry in seasons.entries) {
      final seasonRows = seasonEntry.value;
      if (seasonRows is! List) continue;
      for (final rawEpisode in seasonRows) {
        if (rawEpisode is! Map) continue;
        final episode = Map<String, Object?>.from(rawEpisode);
        final id = _value(episode['id']);
        if (id.isEmpty) continue;
        final info = episode['info'] is Map
            ? Map<String, Object?>.from(episode['info']! as Map)
            : <String, Object?>{};
        final name = decodeProviderHtmlEntities(_value(episode['title'])) ??
            _value(episode['title']);
        final logo = _firstValue([
          info['movie_image'], info['movieImage'], info['cover'],
          info['cover_big'], info['movie_image'],
        ]);
        final duration = _firstValue([info['duration'], info['duration_secs']]);
        final season = _firstValue([episode['season'], seasonEntry.key]);
        final episodeNumber = _firstValue([episode['episode_num'], episode['episode']]);
        rows.add({
          'channelId': id,
          'name': name,
          'cmd': streamUrl(account, id, _value(episode['container_extension'])),
          'logo': logo,
          'season': season,
          'episodeNum': episodeNumber,
          'description': _firstValue([info['plot'], info['overview'], info['description']]),
          'releaseDate': _firstValue([info['released'], info['release_date'], info['releaseDate']]),
          'rating': _firstValue([info['rating'], info['rating_imdb']]),
          'duration': duration,
          'extraJson': const ChannelExtraJsonCompactor().compactObject(info),
        });
      }
    }
    return rows;
  }

  String _firstValue(List<Object?> values) {
    for (final value in values) {
      final text = _value(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<String> fetchEpg(
    Account account,
    String action,
    String streamId,
    http.Client client,
  ) async {
    if (action != 'get_short_epg' && action != 'get_simple_data_table') {
      throw HttpException('Unsupported Xtream EPG action: $action');
    }
    final response = await _fetchPlayerApi(
      account,
      client,
      action: action,
      extraParameters: {'stream_id': streamId},
    );
    return response.body;
  }

  String streamUrl(Account account, String streamId, String container) {
    final base = accountBaseUrl(account);
    if (base.isEmpty || streamId.isEmpty) return '';
    final username = Uri.encodeComponent(_setting(account, 'username'));
    final password = Uri.encodeComponent(_setting(account, 'password'));
    final extension = container.isEmpty ? 'ts' : container;
    return switch (account.action) {
      AccountAction.itv => '$base$username/$password/$streamId',
      AccountAction.vod =>
        '$base'
            'movie/$username/$password/$streamId.$extension',
      AccountAction.series =>
        '$base'
            'series/$username/$password/$streamId.$extension',
    };
  }

  String normalizeBaseUrl(String source) {
    var value = source.trim();
    if (value.isEmpty) return '';
    if (!value.contains('://')) value = 'http://$value';
    final index = value.toLowerCase().indexOf('player_api.php');
    if (index >= 0) value = value.substring(0, index);
    if (!value.endsWith('/')) value = '$value/';
    return value;
  }

  String accountBaseUrl(Account account) {
    final m3uPath = normalizeBaseUrl(_setting(account, 'm3u8Path'));
    return m3uPath.isNotEmpty
        ? m3uPath
        : normalizeBaseUrl(_setting(account, 'url'));
  }

  bool hasMoreBaseUrlCandidates(List<String> candidates, int current) =>
      current + 1 < candidates.length;

  List<String> episodeTitles(String payload, Account account) {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return const [];
    final episodes = decoded['episodes'];
    if (episodes is! Map) return const [];
    final titles = <String>[];
    for (final season in episodes.values) {
      if (season is! List) continue;
      for (final episode in season) {
        if (episode is! Map) continue;
        final title = _value(episode['title']);
        if (title.isNotEmpty) {
          titles.add(decodeProviderHtmlEntities(title) ?? title);
        }
      }
    }
    return titles;
  }

  Future<http.Response> _fetchPlayerApi(
    Account account,
    http.Client client, {
    required String action,
    Map<String, String> extraParameters = const {},
  }) async {
    final candidates = _baseUrlCandidates(account);
    if (candidates.isEmpty) {
      throw const HttpException('Xtream base URL is empty.');
    }
    Object? lastFailure;
    for (final base in candidates) {
      final uri = _playerApiUri(base, account, action, extraParameters);
      final response = await client.get(uri);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      lastFailure = HttpException(
        'Xtream API request failed with HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    throw lastFailure ?? const HttpException('Xtream API request failed.');
  }

  Future<http.StreamedResponse> _fetchPlayerApiStream(
    Account account,
    http.Client client, {
    required String action,
    Map<String, String> extraParameters = const {},
  }) async {
    final candidates = _baseUrlCandidates(account);
    if (candidates.isEmpty) {
      throw const HttpException('Xtream base URL is empty.');
    }
    Object? lastFailure;
    for (final base in candidates) {
      final uri = _playerApiUri(base, account, action, extraParameters);
      final response = await client.send(http.Request('GET', uri));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      await response.stream.listen((_) {}).cancel();
      lastFailure = HttpException(
        'Xtream API request failed with HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    throw lastFailure ?? const HttpException('Xtream API request failed.');
  }

  Uri _playerApiUri(
    String base,
    Account account,
    String action,
    Map<String, String> extraParameters,
  ) => Uri.parse('${base}player_api.php').replace(
    queryParameters: {
      'username': _setting(account, 'username'),
      'password': _setting(account, 'password'),
      'action': action,
      ...extraParameters,
    },
  );

  List<String> _baseUrlCandidates(Account account) {
    final values = <String>[
      normalizeBaseUrl(_setting(account, 'm3u8Path')),
      normalizeBaseUrl(_setting(account, 'url')),
    ];
    final unique = <String>[];
    for (final value in values) {
      if (value.isNotEmpty && !unique.contains(value)) unique.add(value);
    }
    return unique;
  }

  String _categoryAction(AccountAction action) => switch (action) {
    AccountAction.itv => 'get_live_categories',
    AccountAction.vod => 'get_vod_categories',
    AccountAction.series => 'get_series_categories',
  };

  String _channelAction(AccountAction action) => switch (action) {
    AccountAction.itv => 'get_live_streams',
    AccountAction.vod => 'get_vod_streams',
    AccountAction.series => 'get_series',
  };

  String _setting(Account account, String key) =>
      _value(account.providerSettings[key]);

  String _value(Object? value) => value == null ? '' : value.toString();
}

Stream<String> _checkCancellation(
  Stream<String> source,
  bool Function()? isCancelled,
) async* {
  await for (final chunk in source) {
    if (isCancelled?.call() ?? false) throw CatalogueReadCancelled();
    yield chunk;
  }
  if (isCancelled?.call() ?? false) throw CatalogueReadCancelled();
}

Stream<Object?> _decodeJsonArrayRows(Stream<String> source) async* {
  final decoder = _JsonArrayRowsDecoder();
  await for (final chunk in source) {
    for (final row in decoder.addChunk(chunk)) {
      yield row;
    }
  }
  decoder.finish();
}

class _JsonArrayRowsDecoder {
  bool _started = false;
  bool _ended = false;
  bool _expectingValue = false;
  bool _afterItem = false;
  bool _afterComma = false;
  List<String>? _itemParts;
  bool _container = false;
  bool _scalarString = false;
  bool _inString = false;
  bool _escaped = false;
  int _depth = 0;

  Iterable<Object?> addChunk(String chunk) sync* {
    var segmentStart = 0;

    void captureThrough(int endExclusive) {
      final parts = _itemParts;
      if (parts != null && endExclusive > segmentStart) {
        parts.add(chunk.substring(segmentStart, endExclusive));
      }
    }

    for (var index = 0; index < chunk.length; index++) {
      final character = chunk[index];
      var processAgain = true;
      while (processAgain) {
        processAgain = false;
        if (!_started) {
          if (_isJsonWhitespace(character)) continue;
          if (character != '[') {
            throw const FormatException('Expected an Xtream channel array.');
          }
          _started = true;
          _expectingValue = true;
          continue;
        }
        if (_ended) {
          if (_isJsonWhitespace(character)) continue;
          throw const FormatException(
            'Unexpected data after Xtream channel array.',
          );
        }
        if (_itemParts != null) {
          if (_container) {
            if (_inString) {
              if (_escaped) {
                _escaped = false;
              } else if (character == r'\') {
                _escaped = true;
              } else if (character == '"') {
                _inString = false;
              }
            } else if (character == '"') {
              _inString = true;
            } else if (character == '{' || character == '[') {
              _depth++;
            } else if (character == '}' || character == ']') {
              _depth--;
              if (_depth < 0) {
                throw const FormatException('Invalid Xtream JSON array row.');
              }
              if (_depth == 0) {
                captureThrough(index + 1);
                yield _completeItem();
                segmentStart = index + 1;
              }
            }
            continue;
          }
          if (_scalarString) {
            if (_escaped) {
              _escaped = false;
            } else if (character == r'\') {
              _escaped = true;
            } else if (character == '"') {
              _inString = false;
              captureThrough(index + 1);
              yield _completeItem();
              segmentStart = index + 1;
            }
            continue;
          }
          if (character == ',' || character == ']') {
            captureThrough(index);
            yield _completeItem();
            segmentStart = index;
            processAgain = true;
            continue;
          }
          continue;
        }
        if (_expectingValue) {
          if (_isJsonWhitespace(character)) continue;
          if (character == ']') {
            if (_afterComma) {
              throw const FormatException('Trailing comma in Xtream array.');
            }
            _ended = true;
            _expectingValue = false;
            continue;
          }
          if (character == ',') {
            throw const FormatException('Unexpected Xtream channel separator.');
          }
          _beginItem(character);
          segmentStart = index;
          continue;
        }
        if (_afterItem) {
          if (_isJsonWhitespace(character)) continue;
          if (character == ',') {
            _afterItem = false;
            _expectingValue = true;
            _afterComma = true;
            continue;
          }
          if (character == ']') {
            _afterItem = false;
            _ended = true;
            continue;
          }
          throw const FormatException('Expected Xtream channel separator.');
        }
      }
    }
    captureThrough(chunk.length);
  }

  void _beginItem(String firstCharacter) {
    _itemParts = <String>[];
    _container = firstCharacter == '{' || firstCharacter == '[';
    _scalarString = firstCharacter == '"';
    _inString = _scalarString;
    _escaped = false;
    _depth = _container ? 1 : 0;
    _expectingValue = false;
    _afterComma = false;
  }

  Object? _completeItem() {
    final raw = _itemParts!.join();
    final value = jsonDecode(raw);
    _itemParts = null;
    _container = false;
    _scalarString = false;
    _inString = false;
    _escaped = false;
    _depth = 0;
    _afterItem = true;
    _afterComma = false;
    return value;
  }

  void finish() {
    if (!_started || !_ended || _itemParts != null) {
      throw const FormatException('Unexpected end of Xtream channel array.');
    }
  }

  bool _isJsonWhitespace(String character) =>
      character == ' ' ||
      character == '\t' ||
      character == '\n' ||
      character == '\r';
}
