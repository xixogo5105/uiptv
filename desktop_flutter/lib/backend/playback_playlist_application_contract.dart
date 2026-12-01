class PlaybackPlaylistRequestContract {
  const PlaybackPlaylistRequestContract({
    required this.accountId,
    required this.categoryId,
    required this.channelId,
  });

  final String accountId;
  final String categoryId;
  final String channelId;
}

class PlaybackPlaylistResultContract {
  const PlaybackPlaylistResultContract({
    required this.filename,
    required this.body,
  });

  final String filename;
  final String body;
}

class PlaybackPlaylistAccount {
  const PlaybackPlaylistAccount({
    required this.id,
    required this.name,
    required this.cacheEnabled,
  });

  final String id;
  final String name;
  final bool cacheEnabled;
}

class PlaybackPlaylistChannel {
  PlaybackPlaylistChannel({
    required this.id,
    required this.name,
    required this.command,
  });

  final String id;
  final String name;
  String command;
}

class PlaybackPlaylistApplicationContract {
  PlaybackPlaylistApplicationContract({
    required this.getAccountById,
    required this.getCachedChannel,
    required this.getLiveChannel,
    required this.hardRefreshHandshake,
    required this.resolvePlayer,
  });

  final PlaybackPlaylistAccount? Function(String accountId) getAccountById;
  final PlaybackPlaylistChannel? Function(String channelId, String categoryId)
  getCachedChannel;
  final PlaybackPlaylistChannel? Function(
    String categoryId,
    String channelId,
    PlaybackPlaylistAccount account,
  )
  getLiveChannel;
  final void Function(PlaybackPlaylistAccount account) hardRefreshHandshake;
  final String Function(
    PlaybackPlaylistAccount account,
    PlaybackPlaylistChannel channel,
  )
  resolvePlayer;

  bool _handshakeRefreshInvoked = false;
  bool _playerResolutionInvoked = false;
  bool _liveProviderLookupInvoked = false;
  bool _cachedChannelLookupInvoked = false;
  String? _originalChannelCommand;

  PlaybackPlaylistResultContract buildPlaylist(
    PlaybackPlaylistRequestContract request,
  ) {
    final account = getAccountById(request.accountId);
    if (account == null) throw StateError('Account not found');
    final channel = account.cacheEnabled
        ? _readCachedChannel(request)
        : _readLiveChannel(request, account);
    if (channel == null) throw StateError('Channel not found');

    _handshakeRefreshInvoked = true;
    hardRefreshHandshake(account);
    final originalCommand = channel.command;
    _originalChannelCommand = originalCommand;
    channel.command = Uri.decodeComponent(originalCommand.replaceAll('+', ' '));
    _playerResolutionInvoked = true;
    final resolvedUrl = resolvePlayer(account, channel);
    channel.command = originalCommand;
    _originalChannelCommand = channel.command;

    final channelName = _sanitizeTitle(channel.name);
    final body = '#EXTM3U\n'
        '#EXTINF:-1 tvg-id="${_escapeAttribute(account.id)}" '
        'tvg-name="${_escapeAttribute(channelName)}" '
        'group-title="${_escapeAttribute(account.name)}",$channelName\n'
        '$resolvedUrl\n';
    return PlaybackPlaylistResultContract(
      filename:
          '${request.accountId}-${request.categoryId}-${request.channelId}.m3u8',
      body: body,
    );
  }

  bool get handshakeRefreshInvoked => _handshakeRefreshInvoked;
  bool get playerResolutionInvoked => _playerResolutionInvoked;
  bool get liveProviderLookupInvoked => _liveProviderLookupInvoked;
  bool get cachedChannelLookupInvoked => _cachedChannelLookupInvoked;
  String? get originalChannelCommandAfterBuild => _originalChannelCommand;

  PlaybackPlaylistChannel? _readCachedChannel(
    PlaybackPlaylistRequestContract request,
  ) {
    _cachedChannelLookupInvoked = true;
    return getCachedChannel(request.channelId, request.categoryId);
  }

  PlaybackPlaylistChannel? _readLiveChannel(
    PlaybackPlaylistRequestContract request,
    PlaybackPlaylistAccount account,
  ) {
    _liveProviderLookupInvoked = true;
    return getLiveChannel(request.categoryId, request.channelId, account);
  }

  String _escapeAttribute(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').replaceAll('"', "'");

  String _sanitizeTitle(String value) =>
      value.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
}
