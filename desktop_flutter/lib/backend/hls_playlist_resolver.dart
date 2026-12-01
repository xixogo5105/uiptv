/// HLS master-playlist resolution contract used by backend playback routing.
class HlsPlaylistResolver {
  const HlsPlaylistResolver._();

  static Future<String?> resolveHlsPlaylistChain(
    String? source, {
    required Map<String, String> headers,
    required int maxDepth,
    required Future<HlsTextResponse> Function(String uri) fetch,
  }) async {
    if (source == null) return null;
    if (source.trim().isEmpty) return source;
    final visited = <String>{};
    var current = source.trim();
    for (var depth = 0; depth <= maxDepth; depth++) {
      if (!visited.add(current) ||
          depth >= maxDepth ||
          !_isLikelyManifest(current)) {
        return current;
      }
      try {
        final response = await fetch(current);
        if (response.statusCode != 200 ||
            response.body.trim().isEmpty ||
            !_isMasterManifest(response.body)) {
          return current;
        }
        final base = response.requestUri.trim().isEmpty
            ? current
            : response.requestUri;
        final variant = _bestVariantUrl(base, response.body);
        if (variant == null || variant == current) return current;
        current = variant;
      } catch (_) {
        return current;
      }
    }
    return current;
  }

  static bool _isLikelyManifest(String source) {
    final path = Uri.tryParse(source)?.path ?? source.split('?').first;
    final normalized = path.toLowerCase();
    if (normalized.endsWith('.m3u8') || normalized.endsWith('.m3u')) {
      return true;
    }
    final lastSegment = normalized.split('/').last;
    return !lastSegment.contains('.');
  }

  static bool _isMasterManifest(String body) =>
      body.startsWith('#EXTM3U') && body.contains('#EXT-X-STREAM-INF');

  static String? _bestVariantUrl(String baseUrl, String body) {
    final lines = body.split(RegExp(r'\r?\n'));
    String? best;
    var maxBandwidth = -1;
    for (var index = 0; index < lines.length - 1; index++) {
      final line = lines[index].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
      final bandwidth = _bandwidth(line);
      final candidate = lines[index + 1].trim();
      if (candidate.isNotEmpty &&
          !candidate.startsWith('#') &&
          bandwidth > maxBandwidth) {
        maxBandwidth = bandwidth;
        best = candidate;
      }
    }
    if (best == null) return null;
    final variant = Uri.tryParse(best);
    final base = Uri.tryParse(baseUrl);
    if (variant == null || base == null) return null;
    try {
      final resolved = base.resolveUri(variant);
      if (base.hasQuery && !best.contains('?') && !resolved.hasQuery) {
        return resolved.replace(query: base.query).toString();
      }
      return resolved.toString();
    } on FormatException {
      return null;
    }
  }

  static int _bandwidth(String line) {
    final upper = line.toUpperCase();
    final index = upper.indexOf('BANDWIDTH=');
    if (index < 0) return 0;
    var value = line.substring(index + 'BANDWIDTH='.length);
    final comma = value.indexOf(',');
    if (comma >= 0) value = value.substring(0, comma);
    return int.tryParse(value.trim()) ?? 0;
  }
}

class HlsTextResponse {
  const HlsTextResponse({
    required this.requestUri,
    required this.statusCode,
    required this.body,
  });

  final String requestUri;
  final int statusCode;
  final String body;
}
