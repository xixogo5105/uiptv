import 'player_url_resolution.dart';

/// Builds the authenticated stream URL used by the Java Xtreme player.
///
/// Xtreme catalogue commands are provider metadata. Playback URLs are derived
/// from the account credentials and provider channel ID, retaining a command's
/// media extension when it supplies one.
class XtremePlayerUrl {
  const XtremePlayerUrl({this.commands = const PlayerUrlResolution()});

  final PlayerUrlResolution commands;

  String resolve({
    required String action,
    required String baseUrl,
    required String username,
    required String password,
    required String channelId,
    required String command,
    String parentSeriesId = '',
  }) {
    final base = _base(baseUrl);
    if (base.isEmpty || username.trim().isEmpty || password.trim().isEmpty ||
        channelId.trim().isEmpty) {
      return command.trim();
    }
    final normalizedAction = action.trim().toLowerCase();
    final type = parentSeriesId.trim().isNotEmpty || normalizedAction == 'series'
        ? 'series'
        : normalizedAction == 'vod'
        ? 'movie'
        : 'live';
    final extension = _extension(command);
    final resolvedExtension = extension.isNotEmpty
        ? extension
        : type == 'live'
        ? 'ts'
        : 'mp4';
    return '$base$type/${Uri.encodeComponent(username)}/${Uri.encodeComponent(password)}/$channelId.$resolvedExtension';
  }

  String _base(String source) {
    var value = source.trim();
    if (value.isEmpty) return '';
    final apiIndex = value.indexOf('player_api.php');
    if (apiIndex >= 0) value = value.substring(0, apiIndex);
    return value.endsWith('/') ? value : '$value/';
  }

  String _extension(String command) {
    final playable = commands.extractPlayableUrl(command);
    if (playable.isEmpty) return '';
    final uri = Uri.tryParse(playable);
    final path = uri?.path ?? playable.split('?').first.split('#').first;
    final segment = path.substring(path.lastIndexOf('/') + 1);
    final dot = segment.lastIndexOf('.');
    if (dot <= 0 || dot == segment.length - 1) return '';
    final extension = segment.substring(dot + 1);
    return RegExp(r'^[A-Za-z0-9]+$').hasMatch(extension) ? extension : '';
  }
}
