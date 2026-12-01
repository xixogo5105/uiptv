import 'account_directory.dart';

class CachedSeriesChannel {
  const CachedSeriesChannel({
    required this.channelId,
    required this.categoryDatabaseId,
    required this.name,
    required this.command,
  });

  final String channelId;
  final String categoryDatabaseId;
  final String name;
  final String command;
}

abstract interface class StalkerHandshakeGateway {
  void connect(AccountDirectoryView account);
}

class StalkerSeriesChannelService {
  const StalkerSeriesChannelService({
    required this.handshake,
    required this.cachedChannels,
  });

  final StalkerHandshakeGateway handshake;
  final List<CachedSeriesChannel> cachedChannels;

  List<CachedSeriesChannel> get({
    required String providerCategoryId,
    required AccountDirectoryView account,
    required String categoryDatabaseId,
  }) {
    if (account.action != 'series') return const [];
    final cached = cachedChannels
        .where((channel) => channel.categoryDatabaseId == categoryDatabaseId)
        .toList(growable: false);
    if (cached.isNotEmpty) return cached;

    if (account.isNotConnected) handshake.connect(account);
    return const [];
  }
}
