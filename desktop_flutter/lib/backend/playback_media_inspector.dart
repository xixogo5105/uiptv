class PlaybackAccount {
  const PlaybackAccount({required this.type, this.timezone});

  final String type;
  final String? timezone;
}

class PlaybackMediaInfo {
  const PlaybackMediaInfo({
    required this.strategy,
    required this.formatName,
    required this.videoCodec,
    required this.audioCodec,
    required this.durationMs,
  });

  final String strategy;
  final String formatName;
  final String videoCodec;
  final String audioCodec;
  final int durationMs;
}

class PlaybackProbeRequest {
  const PlaybackProbeRequest({
    required this.url,
    required this.method,
    required this.headers,
    required this.maximumBytes,
  });

  final String url;
  final String method;
  final Map<String, String> headers;
  final int maximumBytes;
}

class PlaybackProbeResponse {
  const PlaybackProbeResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, List<String>> headers;
  final List<int> body;
}

typedef PlaybackProbeTransport = PlaybackProbeResponse Function(
  PlaybackProbeRequest request,
);

typedef AsyncPlaybackProbeTransport = Future<PlaybackProbeResponse> Function(
  PlaybackProbeRequest request,
);

/// Identifies browser playback strategy from provider URL and response metadata.
class PlaybackMediaInspector {
  const PlaybackMediaInspector();

  static const _stalkerUserAgent =
      'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 '
      '(KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3';

  PlaybackMediaInfo? inspect(
    String? sourceUrl, {
    PlaybackAccount? account,
    required PlaybackProbeTransport probe,
  }) {
    final url = sourceUrl?.trim() ?? '';
    if (url.isEmpty) return null;
    final hint = inferUrlFormatHint(url);
    if (hint != null) return hint;
    try {
      final response = probe(
        PlaybackProbeRequest(
          url: url,
          method: 'GET',
          headers: buildProbeHeaders(url, account)
            ..['Range'] = 'bytes=0-2047',
          maximumBytes: 2048,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 400) {
        return inferStalkerOnDemandFormat(url, account) ??
            const PlaybackMediaInfo(
              strategy: 'unknown',
              formatName: '',
              videoCodec: '',
              audioCodec: '',
              durationMs: 0,
            );
      }
      final contentType = _firstHeader(response.headers, 'content-type');
      final media = classifyResponse(contentType, response.body);
      if (media.strategy == 'unknown' && _isStalkerOnDemandUrl(url, account)) {
        return inferStalkerOnDemandFormat(url, account);
      }
      return media;
    } catch (_) {
      return inferStalkerOnDemandFormat(url, account) ??
          const PlaybackMediaInfo(
            strategy: 'unknown',
            formatName: '',
            videoCodec: '',
            audioCodec: '',
            durationMs: 0,
          );
    }
  }

  Future<PlaybackMediaInfo?> inspectAsync(
    String? sourceUrl, {
    PlaybackAccount? account,
    required AsyncPlaybackProbeTransport probe,
  }) async {
    final url = sourceUrl?.trim() ?? '';
    if (url.isEmpty) return null;
    final hint = inferUrlFormatHint(url);
    if (hint != null) return hint;
    try {
      final response = await probe(
        PlaybackProbeRequest(
          url: url,
          method: 'GET',
          headers: buildProbeHeaders(url, account),
          maximumBytes: 2048,
        ),
      );
      if (response.statusCode < 200 || response.statusCode >= 400) {
        return inferStalkerOnDemandFormat(url, account) ??
            const PlaybackMediaInfo(
              strategy: 'unknown',
              formatName: '',
              videoCodec: '',
              audioCodec: '',
              durationMs: 0,
            );
      }
      final media = classifyResponse(
        _firstHeader(response.headers, 'content-type'),
        response.body,
      );
      if (media.strategy == 'unknown' && _isStalkerOnDemandUrl(url, account)) {
        return inferStalkerOnDemandFormat(url, account);
      }
      return media;
    } on Object {
      return inferStalkerOnDemandFormat(url, account) ??
          const PlaybackMediaInfo(
            strategy: 'unknown',
            formatName: '',
            videoCodec: '',
            audioCodec: '',
            durationMs: 0,
          );
    }
  }

  PlaybackMediaInfo? inferUrlFormatHint(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    final path = _pathOf(url).toLowerCase();
    final extension = _queryParameter(url, 'extension').toLowerCase();
    final manifest = _queryParameter(url, 'manifest_type').toLowerCase();
    if (path.endsWith('.m3u8') || extension == 'm3u8') {
      return const PlaybackMediaInfo(
        strategy: 'hls',
        formatName: 'hls',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    if (path.endsWith('.mpd') || manifest == 'mpd') {
      return const PlaybackMediaInfo(
        strategy: 'dash',
        formatName: 'dash',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    if (path.endsWith('.ts') ||
        path.endsWith('.m2ts') ||
        extension == 'ts' ||
        extension == 'mpegts') {
      return const PlaybackMediaInfo(
        strategy: 'mpegts',
        formatName: 'mpegts',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    if (path.endsWith('.mp4') || path.endsWith('.m4v')) {
      return const PlaybackMediaInfo(
        strategy: 'native',
        formatName: 'mp4',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    if (path.endsWith('.mkv')) {
      return const PlaybackMediaInfo(
        strategy: 'mkv',
        formatName: 'matroska',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    if (path.endsWith('.avi') || path.endsWith('.wmv')) {
      return const PlaybackMediaInfo(
        strategy: 'unsupported',
        formatName: 'container',
        videoCodec: '',
        audioCodec: '',
        durationMs: 0,
      );
    }
    return null;
  }

  PlaybackMediaInfo? inferStalkerOnDemandFormat(
    String? url,
    PlaybackAccount? account,
  ) => _isStalkerOnDemandUrl(url, account)
      ? const PlaybackMediaInfo(
          strategy: 'mpegts',
          formatName: 'mpegts (Stalker on-demand)',
          videoCodec: '',
          audioCodec: '',
          durationMs: 0,
        )
      : null;

  Map<String, String> buildProbeHeaders(String url, PlaybackAccount? account) {
    final stalker =
        account?.type == 'STALKER_PORTAL' && _isStalkerPortalUrl(url);
    final headers = <String, String>{
      'Range': 'bytes=0-2047',
      'Accept': '*/*',
      'Accept-Encoding': 'identity',
      'User-Agent': stalker ? _stalkerUserAgent : 'Mozilla/5.0',
    };
    if (!stalker) return headers;
    headers['X-User-Agent'] = 'Model: MAG250; Link: WiFi';
    headers['Pragma'] = 'no-cache';
    final origin = _originOf(url);
    if (origin.isNotEmpty) {
      headers['Origin'] = origin;
      headers['Referer'] = '$origin/';
    }
    final mac = _queryParameter(url, 'mac');
    if (mac.isNotEmpty) {
      final timezone = account!.timezone?.trim().isNotEmpty == true
          ? account.timezone!
          : 'Europe/London';
      headers['Cookie'] = 'mac=$mac; stb_lang=en; timezone=$timezone;';
    }
    return headers;
  }

  PlaybackMediaInfo classifyResponse(String? contentType, List<int>? prefix) {
    final type = contentType?.toLowerCase() ?? '';
    final bytes = prefix ?? const <int>[];
    var video = _codecParameter(type, 'video');
    var audio = _codecParameter(type, 'audio');
    final format = _detectFormat(type, bytes);
    if (video.isEmpty && audio.isEmpty) {
      final codecs = _codecList(type);
      video = codecs.$1;
      audio = codecs.$2;
    }
    var strategy = format.$1;
    if (strategy == 'native' && _unsupportedCodecs(video, audio)) {
      strategy = 'unsupported';
    }
    return PlaybackMediaInfo(
      strategy: strategy,
      formatName: format.$2,
      videoCodec: video,
      audioCodec: audio,
      durationMs: 0,
    );
  }

  (String, String) _detectFormat(String type, List<int> bytes) {
    if (type.contains('mpegurl') || _startsWithText(bytes, '#EXTM3U')) {
      return ('hls', 'hls');
    }
    if (type.contains('dash+xml')) return ('dash', 'dash');
    if (type.contains('mp2t') || _hasTransportStreamSync(bytes)) {
      return ('mpegts', 'mpegts');
    }
    if (type.contains('video/mp4') || _hasMp4Signature(bytes)) {
      return ('native', 'mp4');
    }
    if (type.contains('matroska') || _hasMatroskaSignature(bytes)) {
      return ('mkv', 'matroska');
    }
    if (type.contains('mpeg') || _hasMpegProgramStreamSignature(bytes)) {
      return ('unsupported', 'mpeg');
    }
    return ('unknown', '');
  }

  (String, String) _codecList(String type) {
    var video = '';
    var audio = '';
    for (final codec in _codecListParameter(type).split(',')) {
      if (codec.startsWith('avc') ||
          codec.startsWith('hvc') ||
          codec.startsWith('hev')) {
        video = codec;
      }
      if (codec.startsWith('mp4a') || codec.startsWith('aac')) {
        audio = codec;
      }
    }
    return (video, audio);
  }

  String _codecParameter(String type, String kind) {
    for (final codec in _codecListParameter(type).split(',')) {
      final value = codec.trim().toLowerCase();
      if (kind == 'video' &&
          (value.startsWith('avc') ||
              value.startsWith('hvc') ||
              value.startsWith('hev'))) {
        return value;
      }
      if (kind == 'audio' &&
          (value.startsWith('mp4a') || value.startsWith('aac'))) {
        return value;
      }
    }
    return '';
  }

  String _codecListParameter(String type) {
    final index = type.indexOf('codecs=');
    if (index < 0) return '';
    var value = type.substring(index + 7).trim();
    if (value.startsWith('"')) value = value.substring(1);
    final quote = value.indexOf('"');
    final semicolon = value.indexOf(';');
    final end = quote >= 0 ? quote : semicolon;
    return (end >= 0 ? value.substring(0, end) : value).trim();
  }

  bool _unsupportedCodecs(String video, String audio) =>
      (video.isNotEmpty && !_isBrowserVideoCodec(video)) ||
      (audio.isNotEmpty && !_isBrowserAudioCodec(audio));

  bool _isBrowserVideoCodec(String codec) {
    final value = codec.toLowerCase();
    return value.contains('avc') || value.contains('h264');
  }

  bool _isBrowserAudioCodec(String codec) {
    final value = codec.toLowerCase();
    return value.contains('aac') ||
        value.contains('mp4a') ||
        value.contains('mp3');
  }

  String _firstHeader(Map<String, List<String>> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase() &&
          entry.value.isNotEmpty) {
        return entry.value.first;
      }
    }
    return '';
  }

  bool _isStalkerOnDemandUrl(String? url, PlaybackAccount? account) {
    if (account?.type != 'STALKER_PORTAL' || url == null) return false;
    final lower = url.toLowerCase();
    return lower.contains('/play/movie.php') ||
        lower.contains('/vod/play/') ||
        lower.contains('/series/play/');
  }

  bool _isStalkerPortalUrl(String? url) {
    if (url == null) return false;
    final lower = url.toLowerCase();
    return (lower.contains('/live/play/') ||
            lower.contains('/play/live.php') ||
            lower.contains('/play/movie.php')) &&
        (lower.contains('play_token=') || lower.contains('mac='));
  }

  String _originOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme.isEmpty || uri.authority.isEmpty) return '';
    return '${uri.scheme}://${uri.authority}';
  }

  String _pathOf(String url) => Uri.tryParse(url)?.path ?? '';

  String _queryParameter(String? url, String name) {
    if (url == null) return '';
    final query = Uri.tryParse(url)?.query;
    if (query == null) return '';
    for (final entry in query.split('&')) {
      final equals = entry.indexOf('=');
      if (equals > 0 &&
          entry.substring(0, equals).toLowerCase() == name.toLowerCase()) {
        try {
          return Uri.decodeQueryComponent(entry.substring(equals + 1));
        } on FormatException {
          return '';
        }
      }
    }
    return '';
  }

  bool _startsWithText(List<int> bytes, String text) {
    final prefix = String.fromCharCodes(bytes.take(32))
        .replaceFirst(RegExp(r'^\s+'), '');
    return prefix.startsWith(text);
  }

  bool _hasTransportStreamSync(List<int> bytes) =>
      bytes.length > 376 &&
      bytes[0] == 0x47 &&
      bytes[188] == 0x47 &&
      bytes[376] == 0x47;

  bool _hasMp4Signature(List<int> bytes) =>
      bytes.length >= 8 &&
      bytes[4] == 0x66 &&
      bytes[5] == 0x74 &&
      bytes[6] == 0x79 &&
      bytes[7] == 0x70;

  bool _hasMatroskaSignature(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x1a &&
      bytes[1] == 0x45 &&
      bytes[2] == 0xdf &&
      bytes[3] == 0xa3;

  bool _hasMpegProgramStreamSignature(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0 &&
      bytes[1] == 0 &&
      bytes[2] == 1 &&
      bytes[3] == 0xba;
}
