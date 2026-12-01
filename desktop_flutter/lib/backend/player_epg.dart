import 'dart:convert';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'epg_time_parser.dart';

typedef PlayerEpgQuery = ({
  String? accountId,
  String? channelId,
  String? categoryId,
  String? bookmarkId,
  String? providerChannelId,
  String? channelName,
  String? epgId,
});

typedef PlayerEpgResult = ({
  String channelName,
  EpgProgramme? now,
  EpgProgramme? next,
  String guideStatus,
});

typedef PlayerEpgGuideResult = ({
  PlayerEpgResult summary,
  List<EpgProgramme> programmes,
});

typedef PlayerEpgAccountLookup = Future<Account?> Function(String accountId);
typedef PlayerEpgChannelLookup = Future<CatalogueChannel?> Function(
  String accountId,
  String channelDatabaseId,
  String categoryDatabaseId,
);
typedef PlayerEpgProviderChannelLookup = Future<CatalogueChannel?> Function(
  String accountId,
  String providerChannelId,
);
typedef PlayerEpgBookmarkResolver =
    Future<(Account, CatalogueChannel)?> Function(String bookmarkId);
typedef PlayerEpgCategoryOwnership = bool Function(
  String accountId,
  String categoryDatabaseId,
);

class PlayerEpgApplicationService {
  const PlayerEpgApplicationService({
    required this.isEnabled,
    required this.nativeSchedule,
    required this.nowMilliseconds,
    this.accountByDatabaseId,
    this.channelByDatabaseIds,
    this.providerChannelById,
    this.bookmarkResolver,
    this.categoryBelongsToAccount,
  });

  final bool Function() isEnabled;
  final Future<List<EpgProgramme>> Function(Account, CatalogueChannel)
  nativeSchedule;
  final int Function() nowMilliseconds;
  final PlayerEpgAccountLookup? accountByDatabaseId;
  final PlayerEpgChannelLookup? channelByDatabaseIds;
  final PlayerEpgProviderChannelLookup? providerChannelById;
  final PlayerEpgBookmarkResolver? bookmarkResolver;
  final PlayerEpgCategoryOwnership? categoryBelongsToAccount;

  Future<PlayerEpgGuideResult> lookupGuide(PlayerEpgQuery? query) async {
    if (!isEnabled() || query == null) return _emptyGuide();
    final resolved = await _resolve(query);
    if (resolved == null) return _emptyGuide();
    final account = _itvAccount(resolved.$1);
    final programmes = await schedule(account, resolved.$2);
    return (
      summary: _summarize(resolved.$2.name, programmes),
      programmes: programmes,
    );
  }

  Future<PlayerEpgResult> lookup(PlayerEpgQuery? query) async =>
      (await lookupGuide(query)).summary;

  Future<List<EpgProgramme>> lookupSchedule(PlayerEpgQuery? query) async =>
      (await lookupGuide(query)).programmes;

  Future<List<EpgProgramme>> schedule(
    Account account,
    CatalogueChannel channel,
  ) async {
    if (!isEnabled() ||
        account.action != AccountAction.itv ||
        channel.channelId.trim().isEmpty) {
      return const [];
    }
    return nativeSchedule(account, channel);
  }

  Future<PlayerEpgResult> current(
    Account account,
    CatalogueChannel channel,
  ) async {
    if (account.action != AccountAction.itv || channel.channelId.trim().isEmpty) {
      return _emptyResult();
    }
    final programmes = await schedule(account, channel);
    return _summarize(channel.name, programmes);
  }

  Future<(Account, CatalogueChannel)?> _resolve(PlayerEpgQuery query) async {
    final bookmarkId = query.bookmarkId;
    if (bookmarkId != null && bookmarkId.trim().isNotEmpty) {
      return bookmarkResolver == null ? null : bookmarkResolver!(bookmarkId);
    }
    final accountId = query.accountId;
    if (accountId == null || accountId.trim().isEmpty || accountByDatabaseId == null) {
      return null;
    }
    final account = await accountByDatabaseId!(accountId);
    if (account == null) return null;

    final providerChannelId = query.providerChannelId;
    if (providerChannelId != null && providerChannelId.trim().isNotEmpty) {
      final channel = await providerChannelById?.call(
        account.dbId ?? accountId,
        providerChannelId,
      );
      if (channel != null) return (account, channel);
      final epgId = query.epgId;
      final key = account.providerSettings['type'] == 'XTREME_API'
          ? 'epg_channel_id'
          : 'xmltv_id';
      return (
        account,
        CatalogueChannel(
          channelId: providerChannelId,
          name: query.channelName ?? '',
          extraJson: epgId == null || epgId.trim().isEmpty
              ? null
              : jsonEncode({key: epgId}),
        ),
      );
    }

    final channelId = query.channelId;
    final categoryId = query.categoryId;
    if (channelId == null ||
        channelId.trim().isEmpty ||
        categoryId == null ||
        categoryId.trim().isEmpty ||
        channelByDatabaseIds == null ||
        categoryBelongsToAccount == null ||
        !categoryBelongsToAccount!(accountId, categoryId)) {
      return null;
    }
    final channel = await channelByDatabaseIds!(accountId, channelId, categoryId);
    return channel == null ? null : (account, channel);
  }

  Account _itvAccount(Account account) => account.action == AccountAction.itv
      ? account
      : AccountMediaContext.from(account, action: AccountAction.itv)!.toAccount();

  PlayerEpgGuideResult _emptyGuide() => (
    summary: _emptyResult(),
    programmes: const [],
  );

  PlayerEpgResult _emptyResult() => (
    channelName: '',
    now: null,
    next: null,
    guideStatus: '',
  );

  PlayerEpgResult _summarize(String channelName, List<EpgProgramme> programmes) {
    EpgProgramme? now;
    EpgProgramme? next;
    final currentTime = nowMilliseconds();
    for (final programme in programmes) {
      if (programme.start <= currentTime && currentTime < programme.stop) {
        now = programme;
      }
      if (programme.start > currentTime) {
        next = programme;
        break;
      }
    }
    return (
      channelName: channelName,
      now: now,
      next: next,
      guideStatus: now != null || next != null ? 'AVAILABLE' : 'NO_MATCH',
    );
  }
}
