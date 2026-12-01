class DesktopApiV1AccountSummaryInput {
  const DesktopApiV1AccountSummaryInput({
    required this.databaseId,
    required this.accountName,
    required this.type,
    required this.username,
    this.password,
    this.providerUrl,
    this.playlistUrl,
    this.providerToken,
    this.typeDisplay,
    this.expiryDate,
    this.expiryState,
    this.accountStatus = '',
    this.pinToTop = false,
    this.cacheEnabled = true,
    this.webPlaybackProxy = false,
    this.categoryCount = 0,
    this.channelCount = 0,
    this.categoryCountDisplay,
    this.channelCountDisplay,
    this.pinSvgStemPath = '',
    this.pinSvgHeadPath = '',
    this.pinSvgStemFill = '',
    this.pinSvgHeadFill = '',
    this.pinSvgViewBox = '',
    this.pinSvgScale = 1.0,
  });

  final String databaseId;
  final String accountName;
  final String type;
  final String username;
  final String? password;
  final String? providerUrl;
  final String? playlistUrl;
  final String? providerToken;
  final String? typeDisplay;
  final String? expiryDate;
  final String? expiryState;
  final String accountStatus;
  final bool pinToTop;
  final bool cacheEnabled;
  final bool webPlaybackProxy;
  final int categoryCount;
  final int channelCount;
  final String? categoryCountDisplay;
  final String? channelCountDisplay;
  final String pinSvgStemPath;
  final String pinSvgHeadPath;
  final String pinSvgStemFill;
  final String pinSvgHeadFill;
  final String pinSvgViewBox;
  final double pinSvgScale;
}

class DesktopApiV1ChannelInput {
  const DesktopApiV1ChannelInput({
    required this.providerChannelId,
    required this.name,
    required this.playbackCommand,
    this.databaseId = '',
    this.number = '',
    this.logo = '',
    this.description = '',
    this.watched = false,
    this.hd,
    this.status,
  });

  final String providerChannelId;
  final String databaseId;
  final String name;
  final String playbackCommand;
  final String number;
  final String logo;
  final String description;
  final bool watched;
  final Object? hd;
  final Object? status;
}

class DesktopApiV1Dtos {
  const DesktopApiV1Dtos();

  Map<String, Object?> accountSummary(
    DesktopApiV1AccountSummaryInput account,
  ) => {
    'dbId': account.databaseId,
    'accountName': account.accountName,
    'type': account.type,
    'pinToTop': account.pinToTop,
    'cacheEnabled': account.cacheEnabled,
    'webPlaybackProxy': account.webPlaybackProxy,
    'typeDisplay': account.typeDisplay ?? _accountTypeDisplay(account.type),
    'pinSvgStemPath': account.pinSvgStemPath,
    'pinSvgHeadPath': account.pinSvgHeadPath,
    'pinSvgStemFill': account.pinSvgStemFill,
    'pinSvgHeadFill': account.pinSvgHeadFill,
    'pinSvgViewBox': account.pinSvgViewBox,
    'pinSvgScale': account.pinSvgScale,
    'expiryDate': account.expiryDate ?? '',
    'expiryState': account.expiryState ?? 'unknown',
    'accountStatus': account.accountStatus,
    'categoryCount': account.categoryCount,
    'channelCount': account.channelCount,
    'categoryCountDisplay':
        account.categoryCountDisplay ?? '${account.categoryCount}',
    'channelCountDisplay':
        account.channelCountDisplay ?? '${account.channelCount}',
  };

  Map<String, Object?> channel(
    DesktopApiV1ChannelInput channel, {
    String? bookmarkId,
  }) => {
    'dbId': channel.databaseId,
    'name': channel.name,
    'number': channel.number,
    'logo': channel.logo,
    'description': channel.description,
    'watched': channel.watched,
    'hd': channel.hd,
    'status': channel.status,
    'playable': channel.playbackCommand.trim().isNotEmpty,
    'bookmarkId': bookmarkId ?? '',
    'isBookmarked': bookmarkId != null && bookmarkId.trim().isNotEmpty,
    'watchingNow': false,
  };

  String _accountTypeDisplay(String type) => switch (type) {
    'STALKER_PORTAL' => 'Stalker Portal',
    'M3U8_LOCAL' => 'M3U8 Local',
    'M3U8_URL' => 'M3U8 URL',
    'XTREME_API' => 'Xtreme API',
    _ => type.replaceAll('_', ' '),
  };
}
