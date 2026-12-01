import 'account_media_context.dart';

typedef PlayerCommands = ({String primary, String? first, String? second});

class PlayerUrlResolution {
  const PlayerUrlResolution();

  String extractPlayableUrl(String command) {
    final value = command.trim();
    if (value.isEmpty) return value;
    final lower = value.toLowerCase();
    for (final prefix in const ['ffmpeg ', 'ffmpeg+', 'ffmpeg%20']) {
      if (lower.startsWith(prefix)) {
        return value.substring(prefix.length).trim();
      }
    }
    final parts = value.split(' ');
    return parts.length > 1 ? parts.last : value;
  }

  String normalizeStreamUrl(Account account, String source) {
    final value = source.trim();
    if (value.isEmpty) return value;
    final portal = _portalUri(account);
    final scheme = portal?.scheme.isNotEmpty == true ? portal!.scheme : 'http';

    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(value)) {
      final lower = value.toLowerCase();
      final isStalker = account.providerSettings['type'] == 'STALKER_PORTAL';
      if (isStalker &&
          scheme.toLowerCase() == 'http' &&
          lower.startsWith('https://') &&
          (lower.contains('/live/play/') ||
              lower.contains('/play/movie.php'))) {
        return 'http://${value.substring('https://'.length)}';
      }
      return value;
    }
    if (value.startsWith('//')) return '$scheme:$value';
    if (value.startsWith('/')) {
      final host = portal?.host;
      if (host == null || host.isEmpty) return value;
      final port = portal!.hasPort ? ':${portal.port}' : '';
      return '$scheme://$host$port$value';
    }
    if (RegExp(r'^[a-zA-Z0-9.-]+(?::\d+)?/').hasMatch(value)) {
      return '$scheme://$value';
    }
    return value;
  }

  String resolveBestChannelCommand(Account account, PlayerCommands commands) {
    final primary = commands.primary;
    if (account.providerSettings['type'] != 'STALKER_PORTAL' ||
        account.action != AccountAction.itv) {
      return primary;
    }
    for (final candidate in [primary, commands.first, commands.second]) {
      if (candidate != null && isUsableLiveCommand(candidate)) return candidate;
    }
    return primary;
  }

  bool isUsableLiveCommand(String command) {
    var normalized = command.trim().toLowerCase();
    if (normalized.startsWith('ffmpeg ')) {
      normalized = normalized.substring('ffmpeg '.length).trim();
    }
    return normalized.isNotEmpty && !normalized.contains('stream=&');
  }

  bool isLikelyOnDemandPlaybackUrl(String source) {
    final normalized = extractPlayableUrl(source).trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (normalized.contains('/play/movie.php')) {
      return normalized.contains('type=movie') ||
          normalized.contains('type=series');
    }
    if (normalized.contains('/live/play/')) return false;
    return const [
      '.mkv',
      '.mp4',
      '.avi',
      '.mov',
      '.m4v',
      '.wmv',
      '.flv',
      '.webm',
      '.ts',
    ].any(normalized.endsWith);
  }

  Uri? _portalUri(Account account) {
    final source = account.portalUrl.trim();
    if (source.isEmpty) return null;
    try {
      return Uri.parse(source);
    } on FormatException {
      return null;
    }
  }
}
