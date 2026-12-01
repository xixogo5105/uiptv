import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart' show XmlDefaultEntityMapping;
import 'package:xml/xml_events.dart';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'epg_time_parser.dart';
import 'provider_metadata.dart';

class GuideReadCancelled implements Exception {}

class LiveXmltvReader {
  const LiveXmltvReader();

  Future<List<EpgProgramme>> read(
    Stream<List<int>> xml, {
    required String guideId,
    required String channelName,
    required DateTime now,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) throw GuideReadCancelled();
    final state = _LiveXmltvState(guideId, channelName, now.toUtc());
    await for (final batch
        in xml
            .transform(const Utf8Decoder(allowMalformed: true))
            .toXmlEvents(
              entityMapping: const XmlDefaultEntityMapping.html5(),
              validateNesting: true,
            )) {
      for (final event in batch) {
        if (isCancelled?.call() ?? false) throw GuideReadCancelled();
        state.accept(event);
        if (state.done) break;
      }
      if (state.done) break;
    }
    if (isCancelled?.call() ?? false) throw GuideReadCancelled();
    return state.finish();
  }
}

class _LiveXmltvState {
  _LiveXmltvState(String guideId, this.channelName, this.now)
    : requestedId = guideId.trim(),
      selectedId = guideId.trim(),
      selectedPriority = guideId.trim().isEmpty ? 0 : 1;

  final String requestedId;
  final String channelName;
  final DateTime now;
  final List<EpgProgramme> programmes = [];
  String selectedId;
  int selectedPriority;
  bool ambiguous = false;
  String definitionId = '';
  String programmeChannel = '';
  DateTime? start;
  DateTime? stop;
  String title = '';
  String description = '';
  String? capture;
  int captureLimit = 512;
  int captureRunes = 0;
  final StringBuffer capturedText = StringBuffer();
  bool done = false;

  void accept(XmlEvent event) {
    if (event is XmlStartElementEvent) {
      _start(event);
    } else if (event is XmlTextEvent) {
      _append(event.value);
    } else if (event is XmlCDATAEvent) {
      _append(event.value);
    } else if (event is XmlEndElementEvent) {
      _end(_localName(event.name));
    }
  }

  void _start(XmlStartElementEvent event) {
    final name = _localName(event.name);
    final attributes = {
      for (final attribute in event.attributes)
        _localName(attribute.name): attribute.value,
    };
    switch (name) {
      case 'channel':
        definitionId = attributes['id'] ?? '';
        if (requestedId.isNotEmpty && definitionId == requestedId) {
          selectedId = requestedId;
          selectedPriority = 4;
          ambiguous = false;
        }
      case 'display-name':
        if (definitionId.isNotEmpty && programmeChannel.isEmpty) {
          _beginCapture(name, 512);
        }
      case 'programme':
        programmeChannel = attributes['channel'] ?? '';
        start = const EpgTimeParser().xmltvTime(attributes['start'] ?? '');
        stop = const EpgTimeParser().xmltvTime(attributes['stop'] ?? '');
        title = '';
        description = '';
      case 'title':
        if (programmeChannel == selectedId && !ambiguous && title.isEmpty) {
          _beginCapture(name, 512);
        }
      case 'desc':
        if (programmeChannel == selectedId &&
            !ambiguous &&
            description.isEmpty) {
          _beginCapture(name, 2048);
        }
    }
    if (event.isSelfClosing) _end(name);
  }

  void _beginCapture(String name, int limit) {
    capture = name;
    captureLimit = limit;
    captureRunes = 0;
    capturedText.clear();
  }

  void _append(String value) {
    if (capture == null || captureRunes >= captureLimit) return;
    final runes = value.runes.take(captureLimit - captureRunes).toList();
    capturedText.write(String.fromCharCodes(runes));
    captureRunes += runes.length;
  }

  void _end(String name) {
    if (capture == name) {
      final raw = capturedText.toString();
      final text = (decodeProviderHtmlEntities(raw) ?? raw).trim();
      switch (name) {
        case 'display-name':
          _matchDisplayName(text);
        case 'title':
          title = text;
        case 'desc':
          description = text;
      }
      capture = null;
      capturedText.clear();
      captureRunes = 0;
    }
    if (name == 'programme') _finishProgramme();
    if (name == 'channel') definitionId = '';
  }

  void _matchDisplayName(String displayName) {
    var priority = 0;
    if (requestedId.isNotEmpty && requestedId == definitionId) {
      priority = 4;
    } else if (_normalizeGuideName(displayName) ==
        _normalizeGuideName(channelName)) {
      priority = 3;
    } else if (_normalizeQualityName(displayName) ==
        _normalizeQualityName(channelName)) {
      priority = 2;
    }
    if (priority > selectedPriority) {
      selectedId = definitionId;
      selectedPriority = priority;
      ambiguous = false;
    } else if (priority > 1 &&
        priority == selectedPriority &&
        selectedId != definitionId) {
      ambiguous = true;
    }
  }

  void _finishProgramme() {
    final programmeStart = start;
    final programmeStop = stop;
    final cleanTitle = title.trim();
    if (!ambiguous &&
        selectedId.isNotEmpty &&
        programmeChannel == selectedId &&
        programmeStart != null &&
        cleanTitle.isNotEmpty &&
        programmeStart.isAfter(now.subtract(const Duration(days: 1))) &&
        programmeStart.isBefore(now.add(const Duration(days: 7))) &&
        (programmeStop == null || programmeStop.isAfter(now))) {
      if (programmes.length >= 2000) {
        done = true;
      } else {
        programmes.add((
          title: cleanTitle,
          description: description.trim(),
          start: programmeStart.millisecondsSinceEpoch,
          stop: programmeStop?.millisecondsSinceEpoch ?? 0,
        ));
      }
    }
    programmeChannel = '';
    start = null;
    stop = null;
  }

  List<EpgProgramme> finish() {
    if (ambiguous || selectedId.isEmpty) return const [];
    programmes.sort((left, right) => left.start.compareTo(right.start));
    final completed = <EpgProgramme>[];
    for (var index = 0; index < programmes.length; index++) {
      final programme = programmes[index];
      var end = programme.stop;
      if (end <= programme.start && index + 1 < programmes.length) {
        end = programmes[index + 1].start;
      }
      if (end > programme.start) {
        completed.add((
          title: programme.title,
          description: programme.description,
          start: programme.start,
          stop: end,
        ));
      }
    }
    return const EpgSchedules().normalize(completed);
  }
}

String _localName(String value) => value.substring(value.lastIndexOf(':') + 1);

String _normalizeGuideName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _normalizeQualityName(String value) => value
    .toLowerCase()
    .replaceAll(
      RegExp(r'\s*\((144|240|360|480|540|576|720|1080|1440|2160|4320)[pi]\)'),
      '',
    )
    .replaceAll(
      RegExp(r'(?<![a-z0-9])(fhd|uhd|hd|sd|4k|8k|\d{3,4}[pi])(?![a-z0-9])'),
      ' ',
    )
    .replaceAll(RegExp(r'[^a-z0-9+]'), '');

abstract class XmltvGuide {
  factory XmltvGuide(
    Map<String, List<EpgProgramme>> programmes,
    Map<String, String> channelNames,
  ) => _XmltvGuide.fromMaps(programmes, channelNames);

  static Future<XmltvGuide> read(Stream<List<int>> xml, DateTime now) async {
    final reader = _XmltvGuideReader(now.toUtc());
    await for (final batch
        in xml.transform(utf8.decoder).toXmlEvents(validateNesting: true)) {
      for (final event in batch) {
        reader.accept(event);
      }
    }
    return reader.finish();
  }

  List<EpgProgramme> forChannel(String? providerId, String channelName);
  Map<String, String> get icons;
  int get estimatedBytes;
  void close();

  static String normalizeQuality(String value) =>
      _normalizeIndexedQualityName(value);

  static String normalizeIdentifier(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  static String normalizeDisplayName(String value) =>
      _normalizeDisplayName(value);
}

class _XmltvGuide implements XmltvGuide {
  _XmltvGuide(this._programmes, this._names, this._qualityNames, this._icons);

  factory _XmltvGuide.fromMaps(
    Map<String, List<EpgProgramme>> programmes,
    Map<String, String> channelNames,
  ) {
    final names = <String, String>{};
    final ambiguousNames = <String>{};
    final quality = <String, String>{};
    final ambiguousQuality = <String>{};
    for (final entry in channelNames.entries) {
      final normalized = _normalizeName(entry.key);
      if (normalized.isEmpty) continue;
      final previous = names.putIfAbsent(normalized, () => entry.value);
      if (previous != entry.value) ambiguousNames.add(normalized);
      final qualityKey = _normalizeIndexedQualityName(entry.key);
      if (qualityKey.isEmpty) continue;
      final previousQuality = quality.putIfAbsent(
        qualityKey,
        () => entry.value,
      );
      if (previousQuality != entry.value) ambiguousQuality.add(qualityKey);
    }
    for (final key in ambiguousNames) {
      names.remove(key);
    }
    for (final key in ambiguousQuality) {
      quality.remove(key);
    }
    final completed = _completeXmltvProgrammes(programmes);
    return _XmltvGuide(
      Map.unmodifiable(completed),
      Map.unmodifiable(names),
      Map.unmodifiable(quality),
      const {},
    );
  }

  final Map<String, List<EpgProgramme>> _programmes;
  final Map<String, String> _names;
  final Map<String, String> _qualityNames;
  final Map<String, String> _icons;

  @override
  List<EpgProgramme> forChannel(String? providerId, String channelName) {
    String? id;
    if (providerId != null && _programmes.containsKey(providerId)) {
      id = providerId;
    }
    id ??= _names[_normalizeName(channelName)];
    id ??= _names[_normalizeDisplayName(channelName)];
    id ??= _qualityNames[_normalizeIndexedQualityName(channelName)];
    return id == null ? const [] : _programmes[id] ?? const [];
  }

  @override
  Map<String, String> get icons => _icons;

  @override
  int get estimatedBytes {
    var bytes = 256;
    for (final entry in _programmes.entries) {
      bytes += 192 + entry.key.length * 2;
      for (final programme in entry.value) {
        bytes +=
            192 + (programme.title.length + programme.description.length) * 2;
      }
    }
    for (final aliases in [_names, _qualityNames, _icons]) {
      for (final entry in aliases.entries) {
        bytes += 128 + (entry.key.length + entry.value.length) * 2;
      }
    }
    return bytes;
  }

  @override
  void close() {}
}

class _XmltvGuideReader {
  _XmltvGuideReader(this.now);

  final DateTime now;
  final _programmes = <String, List<EpgProgramme>>{};
  final _names = <String, String>{};
  final _qualityNames = <String, String>{};
  final _icons = <String, String>{};
  final _ambiguousNames = <String>{};
  final _ambiguousQualityNames = <String>{};
  String? _channelId;
  String _programmeChannel = '';
  DateTime? _start;
  DateTime? _stop;
  String _title = '';
  String _description = '';
  String? _capture;
  final StringBuffer _capturedText = StringBuffer();
  int _programmeCount = 0;
  int _retainedMetadataBytes = 0;

  void accept(XmlEvent event) {
    if (event is XmlStartElementEvent) {
      _startElement(event);
    } else if (event is XmlTextEvent) {
      _appendText(event.value);
    } else if (event is XmlCDATAEvent) {
      _appendText(event.value);
    } else if (event is XmlEndElementEvent) {
      _endElement(event.name);
    }
  }

  void _startElement(XmlStartElementEvent event) {
    final attributes = {
      for (final attribute in event.attributes) attribute.name: attribute.value,
    };
    switch (event.name) {
      case 'channel':
        _channelId = attributes['id'];
        break;
      case 'display-name':
        if (_channelId != null && _programmeChannel.isEmpty) {
          _beginCapture('display-name');
        }
        break;
      case 'icon':
        final icon = attributes['src']?.trim() ?? '';
        if (_channelId != null &&
            _programmeChannel.isEmpty &&
            icon.isNotEmpty &&
            icon.length <= 4096) {
          _icons.putIfAbsent(_channelId!, () => icon);
          _retainMetadata(256 + icon.length * 4);
        }
        break;
      case 'programme':
        _programmeChannel = attributes['channel'] ?? '';
        _lastProgrammeChannel = _programmeChannel;
        final parser = const EpgTimeParser();
        _start = parser.xmltvTime(attributes['start'] ?? '');
        _stop = parser.xmltvTime(attributes['stop'] ?? '');
        _title = '';
        _description = '';
        break;
      case 'title':
        if (_programmeChannel.isNotEmpty && _title.isEmpty) {
          _beginCapture('title', limit: 512);
        }
        break;
      case 'desc':
        if (_programmeChannel.isNotEmpty && _description.isEmpty) {
          _beginCapture('desc', limit: 2048);
        }
        break;
    }
    if (event.isSelfClosing) _endElement(event.name);
  }

  int _captureLimit = 512;
  void _beginCapture(String name, {int limit = 512}) {
    _capture = name;
    _captureLimit = limit;
    _capturedText.clear();
  }

  void _appendText(String value) {
    if (_capture == null || _capturedText.length >= _captureLimit) return;
    final remaining = _captureLimit - _capturedText.length;
    _capturedText.write(String.fromCharCodes(value.runes.take(remaining)));
  }

  void _endElement(String name) {
    if (_capture == name) {
      final captured = _capturedText.toString().trim();
      switch (name) {
        case 'display-name':
          _addChannelName(captured);
          break;
        case 'title':
          _title = captured;
          break;
        case 'desc':
          _description = captured;
          break;
      }
      _capture = null;
      _capturedText.clear();
    }
    if (name == 'programme') _finishProgramme();
    if (name == 'channel') _channelId = null;
  }

  void _addChannelName(String value) {
    final name = _normalizeName(value);
    if (_channelId == null || name.isEmpty) return;
    _retainMetadata(256 + name.length * 4);
    final previous = _names.putIfAbsent(name, () => _channelId!);
    if (previous != _channelId) _ambiguousNames.add(name);
    final quality = _normalizeIndexedQualityName(value);
    if (quality.isEmpty) return;
    final previousQuality = _qualityNames.putIfAbsent(
      quality,
      () => _channelId!,
    );
    if (previousQuality != _channelId) _ambiguousQualityNames.add(quality);
  }

  void _finishProgramme() {
    final start = _start;
    final stop = _stop;
    final title = (decodeProviderHtmlEntities(_title) ?? _title).trim();
    final description =
        (decodeProviderHtmlEntities(_description) ?? _description).trim();
    _programmeChannel = '';
    if (start == null ||
        title.isEmpty ||
        !start.isAfter(now.subtract(const Duration(days: 1))) ||
        !start.isBefore(now.add(const Duration(days: 7))) ||
        (stop != null &&
            !stop.isAfter(now.subtract(const Duration(hours: 6))))) {
      return;
    }
    if (++_programmeCount > 200000) {
      throw ArgumentError('Guide exceeds programme limit');
    }
    _programmes.putIfAbsent(_lastProgrammeChannel, () => <EpgProgramme>[]).add((
      title: title,
      description: description,
      start: start.millisecondsSinceEpoch,
      stop: stop?.millisecondsSinceEpoch ?? 0,
    ));
  }

  String _lastProgrammeChannel = '';

  void _retainMetadata(int bytes) {
    _retainedMetadataBytes += bytes;
    if (_retainedMetadataBytes > 32 * 1024 * 1024) {
      throw ArgumentError('Guide exceeds metadata size limit');
    }
  }

  XmltvGuide finish() {
    _ambiguousNames.forEach(_names.remove);
    _ambiguousQualityNames.forEach(_qualityNames.remove);
    _qualityNames.remove('');
    final complete = _completeXmltvProgrammes(_programmes);
    return _XmltvGuide(
      Map.unmodifiable(complete),
      Map.unmodifiable(_names),
      Map.unmodifiable(_qualityNames),
      Map.unmodifiable(_icons),
    );
  }
}

String _normalizeName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _normalizeDisplayName(String value) => _normalizeName(value)
    .replaceAll(
      RegExp(r'\s*\((144|240|360|480|540|576|720|1080|1440|2160|4320)[pi]\)'),
      '',
    )
    .replaceAll(RegExp(r'\s*\[geo-blocked\]'), '')
    .trim();

String _normalizeIndexedQualityName(String value) {
  var normalized = _normalizeDisplayName(value)
      .replaceAll(
        RegExp(
          r'(?<![\p{L}\p{N}])(?:fhd|uhd|hd|sd|4k|8k|\d{3,4}[pi])(?![\p{L}\p{N}])',
          unicode: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\([\s|/,-]*\)|\[[\s|/,-]*\]'), ' ')
      .trim();
  normalized = normalized.replaceAll(RegExp(r'^[\s|/,-]+|[\s|/,-]+$'), '');
  normalized = normalized.replaceAll(RegExp(r'[Ⓐ-Ⓩⓐ-ⓩ]'), '');
  return normalized.replaceAll(RegExp(r'[^\p{L}\p{N}+]', unicode: true), '');
}

Map<String, List<EpgProgramme>> _completeXmltvProgrammes(
  Map<String, List<EpgProgramme>> source,
) {
  final schedules = const EpgSchedules();
  final result = <String, List<EpgProgramme>>{};
  for (final entry in source.entries) {
    final values = entry.value.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final completed = <EpgProgramme>[];
    for (var index = 0; index < values.length; index++) {
      final programme = values[index];
      var stop = programme.stop;
      if (stop <= programme.start) {
        stop = index + 1 < values.length ? values[index + 1].start : 0;
      }
      if (stop > programme.start) {
        completed.add((
          title: programme.title,
          description: programme.description,
          start: programme.start,
          stop: stop,
        ));
      }
    }
    result[entry.key] = List.unmodifiable(schedules.normalize(completed));
  }
  return result;
}

typedef EpgSettings = ({
  bool enabled,
  String globalSource,
  bool legacyPlaybackOnly,
});

class EpgApplicationService {
  const EpgApplicationService({
    required this._readSettings,
    required this._now,
    required this._nativeSchedule,
  });

  final EpgSettings Function() _readSettings;
  final DateTime Function() _now;
  final Future<List<EpgProgramme>> Function(Account, CatalogueChannel)
  _nativeSchedule;

  bool get playbackOnly => true;

  bool get backgroundRefreshEnabled => false;

  void enrichCached(List<CatalogueChannel> channels) {
    for (final channel in channels) {
      channel.epgNow = null;
      channel.epgNext = null;
    }
  }

  Future<List<EpgProgramme>> schedule(
    Account account,
    CatalogueChannel channel,
  ) async {
    if (!_readSettings().enabled || account.action != AccountAction.itv) {
      return const [];
    }
    final type = account.providerSettings['type'];
    if (type == 'STALKER_PORTAL' || type == 'XTREME_API') {
      final native = await _nativeSchedule(account, channel);
      if (usable(native)) return _shift(channel, native);
    }
    for (final source in await accountSources(account)) {
      try {
        final rows = await const LiveXmltvReader().read(
          _readGuideSource(source),
          guideId: guideId(account, channel),
          channelName: channel.name,
          now: _now(),
        );
        if (rows.isNotEmpty) return _shift(channel, rows);
      } on Exception {
        continue;
      }
    }
    return const [];
  }

  List<String> parseSources(String? value) {
    if (value == null || value.trim().isEmpty) return const [];
    final sources = <String>[];
    for (final source in value.split(
      RegExp(r'(?:\r?\n|\r|[,;|]+|\t+| {2,})'),
    )) {
      final normalized = source.trim();
      if (normalized.isNotEmpty && !sources.contains(normalized)) {
        sources.add(normalized);
      }
    }
    return List.unmodifiable(sources);
  }

  String guideId(Account account, CatalogueChannel channel) {
    Map<String, Object?> metadata;
    try {
      final decoded = jsonDecode(channel.extraJson ?? '');
      metadata = decoded is Map ? Map<String, Object?>.from(decoded) : const {};
    } on FormatException {
      metadata = const {};
    }
    final fields = account.providerSettings['type'] == 'XTREME_API'
        ? const ['epg_channel_id']
        : const ['xmltv_id', 'epg_id', 'tvg-id'];
    for (final field in fields) {
      final id = metadata[field];
      if (id is String && id.trim().isNotEmpty) return id.trim();
    }
    return account.providerSettings['type'] == 'XTREME_API'
        ? ''
        : channel.channelId;
  }

  bool usable(List<EpgProgramme> programmes) {
    final now = _now().millisecondsSinceEpoch;
    return programmes.any(
      (programme) =>
          programme.stop > now &&
          programme.stop > programme.start &&
          programme.title.trim().isNotEmpty &&
          !_isGenericEpgTitle(programme.title),
    );
  }

  Future<List<String>> accountSources(Account account) async {
    final configured = parseSources(account.providerSettings['epg'] as String?);
    if (configured.isNotEmpty) return configured;
    final type = account.providerSettings['type'];
    if (type != 'M3U8_LOCAL' && type != 'M3U8_URL') return const [];
    final playlist = account.providerSettings['m3u8Path'];
    if (playlist is! String || playlist.trim().isEmpty) return const [];
    try {
      String header = '';
      var lineCount = 0;
      await for (final line in _readGuideLines(playlist)) {
        lineCount++;
        final candidate = line.replaceAll('\uFEFF', '').trim();
        if (candidate.startsWith('#EXTM3U')) {
          header = candidate;
          break;
        }
        if (lineCount == 20) break;
      }
      for (final field in ['x-tvg-url', 'url-tvg', 'tvg-url']) {
        final raw = _playlistHeaderAttribute(header, field);
        final urls = parseSources(raw);
        if (urls.isNotEmpty) {
          final base = _sourceUri(playlist);
          return urls
              .map((url) => base.resolve(url).toString())
              .toList(growable: false);
        }
      }
    } on Exception {
      return const [];
    }
    return const [];
  }

  List<EpgProgramme> _shift(
    CatalogueChannel channel,
    List<EpgProgramme> programmes,
  ) {
    try {
      final decoded = jsonDecode(channel.extraJson ?? '');
      final m3u = decoded is Map ? decoded['m3u'] : null;
      final value = m3u is Map ? m3u['tvg-shift'] : null;
      final hours = value is num
          ? value.toDouble()
          : double.parse(value.toString());
      if (!hours.isFinite || hours == 0 || hours.abs() > 24) return programmes;
      final offset = (hours * Duration.millisecondsPerHour).round();
      return programmes
          .map(
            (programme) => (
              title: programme.title,
              description: programme.description,
              start: programme.start + offset,
              stop: programme.stop + offset,
            ),
          )
          .toList(growable: false);
    } on Object {
      return programmes;
    }
  }

  Stream<String> _readGuideLines(String source) =>
      _readGuideSource(source)
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());

  Stream<List<int>> _readGuideSource(String source) async* {
    final uri = _sourceUri(source);
    if (uri.scheme == 'file') {
      final data = await _maybeGunzip(
        File.fromUri(uri).openRead().timeout(const Duration(seconds: 60)),
      );
      yield* _timedGuideSource(data);
      return;
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      final client = HttpClient();
      try {
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 10));
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException(
            'EPG HTTP failure: ${response.statusCode}',
            uri: uri,
          );
        }
        final data = await _maybeGunzip(
          response.timeout(const Duration(seconds: 60)),
        );
        yield* _timedGuideSource(data);
      } finally {
        client.close(force: true);
      }
      return;
    }
    final data = await _maybeGunzip(
      File(source).openRead().timeout(const Duration(seconds: 60)),
    );
    yield* _timedGuideSource(data);
  }

  Future<Stream<List<int>>> _maybeGunzip(Stream<List<int>> source) async {
    final iterator = StreamIterator<List<int>>(source);
    final prefix = BytesBuilder(copy: false);
    var prefixLength = 0;
    while (prefixLength < 2 && await iterator.moveNext()) {
      final chunk = iterator.current;
      prefix.add(chunk);
      prefixLength += chunk.length;
    }
    final initial = prefix.takeBytes();
    final compressed =
        initial.length >= 2 && initial[0] == 0x1f && initial[1] == 0x8b;

    Stream<List<int>> replay() async* {
      try {
        if (initial.isNotEmpty) yield initial;
        while (await iterator.moveNext()) {
          yield iterator.current;
        }
      } finally {
        await iterator.cancel();
      }
    }

    final raw = replay();
    return compressed ? gzip.decoder.bind(raw) : raw;
  }

  Stream<List<int>> _timedGuideSource(Stream<List<int>> source) =>
      source.timeout(const Duration(seconds: 60));

  Uri _sourceUri(String source) {
    final parsed = Uri.tryParse(source);
    if (parsed != null &&
        (parsed.scheme == 'http' ||
            parsed.scheme == 'https' ||
            parsed.scheme == 'file')) {
      return parsed;
    }
    return Uri.file(source);
  }

  String _playlistHeaderAttribute(String header, String field) {
    final match = RegExp(
      '${RegExp.escape(field)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s,]+))',
      caseSensitive: false,
    ).firstMatch(header);
    return match?.group(1) ?? match?.group(2) ?? match?.group(3) ?? '';
  }
}

bool _isGenericEpgTitle(String title) {
  const genericTitles = {
    'news',
    'sport',
    'sports',
    'movie',
    'movies',
    'film',
    'series',
    'episode',
    'programme',
    'program',
    'show',
    'live',
    'live tv',
    'music',
    'documentary',
    'tba',
    'tbc',
    'to be announced',
    'to be confirmed',
    'unknown',
  };
  final normalized = title
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\p{P}]+', unicode: true), ' ')
      .trim();
  return genericTitles.contains(normalized);
}

typedef EpgNameRule = ({String token, String kind});

abstract class EpgNameRules {
  factory EpgNameRules(List<EpgNameRule> rules) =>
      _ConfiguredEpgNameRules(rules);

  List<EpgNameRule> get rules;
  String get fingerprint;
  String display(String value);
  String quality(String value);
  Map<String, String> aliases(
    Map<String, String> candidates, {
    required bool quality,
  });
}

class _ConfiguredEpgNameRules implements EpgNameRules {
  _ConfiguredEpgNameRules(List<EpgNameRule> input)
    : _rules = List.unmodifiable(_orderedRules(input)),
      _annotations = _rulePattern(
        _orderedRules(input),
        'annotation',
        grouped: true,
      ),
      _qualities = _rulePattern(
        _orderedRules(input),
        'quality',
        grouped: false,
      ),
      _fingerprint = _javaRuleListHash(_orderedRules(input));

  final List<EpgNameRule> _rules;
  final RegExp _annotations;
  final RegExp _qualities;
  final String _fingerprint;

  @override
  List<EpgNameRule> get rules => _rules;

  @override
  String get fingerprint => _fingerprint;

  @override
  String display(String value) {
    final normalized = _normalizeName(value).replaceAll(_annotations, ' ');
    return _normalizeName(normalized);
  }

  @override
  String quality(String value) {
    if (value.trimLeft().startsWith('###')) return '';
    final stripped = display(value).replaceAll(_qualities, ' ');
    return stripped
        .replaceAll(RegExp(r'[Ⓐ-Ⓩⓐ-ⓩ]'), '')
        .replaceAll(RegExp(r'[^\p{L}\p{N}+]', unicode: true), '');
  }

  @override
  Map<String, String> aliases(
    Map<String, String> candidates, {
    required bool quality,
  }) {
    final result = <String, String>{};
    final ambiguous = <String>{};
    for (final entry in candidates.entries) {
      final key = quality ? this.quality(entry.key) : display(entry.key);
      if (key.isEmpty) continue;
      final previous = result.putIfAbsent(key, () => entry.value);
      if (previous != entry.value) ambiguous.add(key);
    }
    for (final key in ambiguous) {
      result.remove(key);
    }
    return Map.unmodifiable(result);
  }
}

List<EpgNameRule> _orderedRules(List<EpgNameRule> rules) {
  final unique = rules.toSet().toList()
    ..sort((a, b) {
      final byToken = a.token.compareTo(b.token);
      return byToken != 0 ? byToken : a.kind.compareTo(b.kind);
    });
  return unique;
}

RegExp _rulePattern(
  List<EpgNameRule> rules,
  String kind, {
  required bool grouped,
}) {
  final tokens =
      rules
          .where((rule) => rule.kind == kind)
          .map((rule) => rule.token)
          .toList()
        ..sort((a, b) {
          final byLength = b.length.compareTo(a.length);
          return byLength != 0 ? byLength : a.compareTo(b);
        });
  final alternatives = tokens.isEmpty
      ? r'(?!)'
      : tokens.map(RegExp.escape).join('|');
  final pattern = grouped
      ? '\\(\\s*(?:$alternatives)\\s*\\)|\\[\\s*(?:$alternatives)\\s*\\]'
      : '(?<![\\p{L}\\p{N}])(?:$alternatives)(?![\\p{L}\\p{N}])';
  return RegExp(pattern, caseSensitive: false, unicode: true);
}

String _javaRuleListHash(List<EpgNameRule> rules) {
  var listHash = 1;
  for (final rule in rules) {
    final recordHash =
        (31 * (31 + _javaStringHash(rule.token)) + _javaStringHash(rule.kind)) &
        0xffffffff;
    listHash = (31 * listHash + recordHash) & 0xffffffff;
  }
  return listHash.toRadixString(16);
}

int _javaStringHash(String value) {
  var hash = 0;
  for (final unit in value.codeUnits) {
    hash = (31 * hash + unit) & 0xffffffff;
  }
  return hash;
}

class EpgSchedules {
  const EpgSchedules();

  static const _genericTitles = {
    'movie',
    'movies',
    'film',
    'films',
    'cinema',
    'drama',
    'series',
    'tv series',
    'episode',
    'programme',
    'program',
    'programming',
    'tv programme',
    'tv program',
    'show',
    'tv show',
    'entertainment',
    'general entertainment',
    'music',
    'sports',
    'sport',
    'news',
    'live',
    'live tv',
    'documentary',
    'comedy',
    'cartoon',
    'children',
    'kids',
    'religious',
    'teleshopping',
    'shopping',
    'action',
    'romance',
    'thriller',
    'adventure',
    'horror',
    'family',
    'suspense',
    'musical',
    'serial',
    'serials',
    'reality',
    'reality show',
    'lifestyle',
    'travel',
    'cooking',
    'animation',
    'soap',
    'soap opera',
    'talk show',
    'infomercial',
    'paid programming',
    'cricket',
    'football',
    'tennis',
    'hockey',
    'basketball',
    'baseball',
    'rugby',
    'motor sport',
    'motorsport',
    'sports programme',
    'religious programme',
    'news bulletin',
    'news update',
    'tba',
    'tbc',
    't b a',
    't b c',
    'to be announced',
    'to be confirmed',
    'no details',
    'no details available',
    'no programme details',
    'no programme details available',
    'no program details',
    'no program details available',
    'programme details unavailable',
    'program details unavailable',
    'no programme guide available',
    'no guide available',
    'no guide data available',
    'guide source unavailable',
    'no information',
    'no information available',
    'no info',
    'no data',
    'no data available',
    'no programme information',
    'no program information',
    'programme information unavailable',
    'no programme information available',
    'no program information available',
    'program information unavailable',
    'schedule unavailable',
    'not available',
    'unknown',
    'película',
    'pelicula',
    'películas',
    'filme',
    'filmes',
    'émission',
    'emission',
    'programm',
    'фильм',
    'программа',
    'фільм',
    'програма',
    'फिल्म',
    'फ़िल्म',
    'कार्यक्रम',
    'فلم',
    'پروگرام',
    '电影',
    '電影',
    '节目',
    '節目',
    '映画',
    '番組',
    '영화',
    '프로그램',
  };

  bool isGenericTitle(String? title) {
    if (title == null || title.trim().isEmpty) return true;
    final normalized = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\p{P}]+', unicode: true), ' ')
        .trim();
    return _genericTitles.contains(normalized);
  }

  List<EpgProgramme> normalize(List<EpgProgramme> programmes) {
    final valid = programmes.toSet().where((p) => p.stop > p.start).toList();
    return _resolveIntervals(valid, (a, b) => _comparePrograms(a, b));
  }

  List<EpgProgramme> preferSources(List<List<EpgProgramme>> sources) {
    final entries = <_EpgCandidate>[];
    for (var source = 0; source < sources.length; source++) {
      for (final programme in sources[source]) {
        if (programme.stop > programme.start) {
          entries.add(_EpgCandidate(programme, source));
        }
      }
    }
    final points = <int>{};
    for (final entry in entries) {
      points
        ..add(entry.programme.start)
        ..add(entry.programme.stop);
    }
    final boundaries = points.toList()..sort();
    final active = <_EpgCandidate>[];
    final result = <EpgProgramme>[];
    _EpgCandidate? previousWinner;
    for (var index = 0; index + 1 < boundaries.length; index++) {
      final start = boundaries[index];
      final stop = boundaries[index + 1];
      active.removeWhere((entry) => entry.programme.stop == start);
      active.addAll(entries.where((entry) => entry.programme.start == start));
      if (active.isEmpty) {
        previousWinner = null;
        continue;
      }
      active.sort(_compareCandidates);
      final winner = active.first;
      if (winner == previousWinner && result.last.stop == start) {
        final previous = result.removeLast();
        result.add((
          title: previous.title,
          description: previous.description,
          start: previous.start,
          stop: stop,
        ));
      } else {
        result.add((
          title: winner.programme.title,
          description: winner.programme.description,
          start: start,
          stop: stop,
        ));
      }
      previousWinner = winner;
    }
    return result;
  }

  List<EpgProgramme> _resolveIntervals(
    List<EpgProgramme> entries,
    int Function(EpgProgramme, EpgProgramme) compare,
  ) {
    final points = <int>{};
    for (final entry in entries) {
      points
        ..add(entry.start)
        ..add(entry.stop);
    }
    final boundaries = points.toList()..sort();
    final active = <EpgProgramme>[];
    final result = <EpgProgramme>[];
    EpgProgramme? previousWinner;
    for (var index = 0; index + 1 < boundaries.length; index++) {
      final start = boundaries[index];
      final stop = boundaries[index + 1];
      active.removeWhere((entry) => entry.stop == start);
      active.addAll(entries.where((entry) => entry.start == start));
      if (active.isEmpty) {
        previousWinner = null;
        continue;
      }
      active.sort(compare);
      final winner = active.first;
      if (winner == previousWinner && result.last.stop == start) {
        final previous = result.removeLast();
        result.add((
          title: previous.title,
          description: previous.description,
          start: previous.start,
          stop: stop,
        ));
      } else {
        result.add((
          title: winner.title,
          description: winner.description,
          start: start,
          stop: stop,
        ));
      }
      previousWinner = winner;
    }
    return result;
  }

  int _comparePrograms(EpgProgramme a, EpgProgramme b) {
    var result = _genericRank(a.title).compareTo(_genericRank(b.title));
    if (result != 0) return result;
    result = b.start.compareTo(a.start);
    if (result != 0) return result;
    result = b.stop.compareTo(a.stop);
    if (result != 0) return result;
    result = a.title.compareTo(b.title);
    if (result != 0) return result;
    return a.description.compareTo(b.description);
  }

  int _compareCandidates(_EpgCandidate a, _EpgCandidate b) {
    var result = _genericRank(a.programme.title)
        .compareTo(_genericRank(b.programme.title));
    if (result != 0) return result;
    result = a.source.compareTo(b.source);
    if (result != 0) return result;
    result = b.programme.start.compareTo(a.programme.start);
    if (result != 0) return result;
    result = a.programme.stop.compareTo(b.programme.stop);
    if (result != 0) return result;
    result = a.programme.title.compareTo(b.programme.title);
    if (result != 0) return result;
    return a.programme.description.compareTo(b.programme.description);
  }

  int _genericRank(String title) => isGenericTitle(title) ? 1 : 0;
}

class _EpgCandidate {
  const _EpgCandidate(this.programme, this.source);

  final EpgProgramme programme;
  final int source;

  @override
  bool operator ==(Object other) =>
      other is _EpgCandidate &&
      other.programme == programme &&
      other.source == source;

  @override
  int get hashCode => Object.hash(programme, source);
}

class NativeEpgSchedule {
  const NativeEpgSchedule({
    required this._isEnabled,
    required this._now,
    required this._fetchStalker,
    required this._fetchXtream,
  });

  final bool Function() _isEnabled;
  final DateTime Function() _now;
  final Future<List<String>> Function(Account account, CatalogueChannel channel)
  _fetchStalker;
  final Future<String> Function(
    Account account,
    String action,
    String providerChannelId,
  )
  _fetchXtream;

  Future<List<EpgProgramme>> schedule(
    Account? account,
    CatalogueChannel channel,
  ) async {
    if (!_isEnabled() ||
        account == null ||
        account.action != AccountAction.itv ||
        channel.channelId.trim().isEmpty) {
      return const [];
    }
    final providerType = account.providerSettings['type']?.toString() ?? '';
    final parser = const EpgTimeParser();
    final now = _now().millisecondsSinceEpoch;
    try {
      if (providerType == 'STALKER_PORTAL') {
        if (account.isNotConnected) return const [];
        final payloads = await _fetchStalker(account, channel);
        for (final payload in payloads) {
          if (!_isEnabled()) return const [];
          final programmes = parser.parseProviderProgrammes(
            payload,
            encoded: false,
            sourceTimezone: 'UTC',
            channelId: channel.channelId,
            nowMilliseconds: now,
          );
          if (programmes.isNotEmpty) return programmes;
        }
      }
      if (providerType == 'XTREME_API') {
        for (final action in const ['get_simple_data_table', 'get_short_epg']) {
          if (!_isEnabled()) return const [];
          final payload = await _fetchXtream(
            account,
            action,
            channel.channelId,
          );
          final programmes = parser.parseProviderProgrammes(
            payload,
            encoded: true,
            sourceTimezone: 'UTC',
            channelId: channel.channelId,
            nowMilliseconds: now,
          );
          if (programmes.isNotEmpty) return programmes;
        }
      }
    } on Exception {
      return const [];
    }
    return const [];
  }
}
