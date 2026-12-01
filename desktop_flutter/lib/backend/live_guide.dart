import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'epg_time_parser.dart';
import 'dart:convert';

class LiveGuideRow {
  const LiveGuideRow({
    required this.accountId,
    required this.accountName,
    required this.bookmarkId,
    required this.channel,
    this.programmes = const [],
    this.nativeProvider = false,
  });

  final String accountId;
  final String accountName;
  final String bookmarkId;
  final CatalogueChannel channel;
  final List<EpgProgramme> programmes;
  final bool nativeProvider;
}

class LiveGuide {
  const LiveGuide({
    required this.isEnabled,
    required this.findAccount,
    this.listLiveChannels = _emptyChannels,
    required this.schedule,
    this.listBookmarks = _emptyBookmarks,
    this.findAccountByName = _noAccount,
  });

  final bool Function() isEnabled;
  final Account? Function(String accountId) findAccount;
  final Future<List<CatalogueChannel>> Function(String accountId)
  listLiveChannels;
  final Future<List<EpgProgramme>> Function(Account, CatalogueChannel) schedule;
  final List<PlaybackBookmark> Function() listBookmarks;
  final Account? Function(String accountName) findAccountByName;

  static Future<List<CatalogueChannel>> _emptyChannels(String _) async => [];
  static List<PlaybackBookmark> _emptyBookmarks() => const [];
  static Account? _noAccount(String _) => null;

  Future<List<LiveGuideRow>> list(
    String? accountId, {
    void Function(List<LiveGuideRow>)? channelsReady,
  }) async {
    if (!isEnabled()) return const [];
    final requestedAccountId = accountId?.trim() ?? '';
    if (requestedAccountId.isNotEmpty) {
      final account = findAccount(requestedAccountId);
      if (account == null) return const [];
      account.action = AccountAction.itv;
      final channels = await listLiveChannels(requestedAccountId);
      final rows = channels
          .map(
            (channel) => LiveGuideRow(
              accountId: requestedAccountId,
              accountName: account.accountName,
              bookmarkId: '',
              channel: channel,
              nativeProvider: nativeProvider(account),
            ),
          )
          .toList(growable: false);
      channelsReady?.call(List.unmodifiable(rows));
      return rows;
    }

    final seen = <String>{};
    final rows = <LiveGuideRow>[];
    for (final bookmark in listBookmarks()) {
      final account = findAccountByName(bookmark.accountName ?? '');
      final action = _bookmarkAction(bookmark.mode);
      final row = bookmarkRow(
        bookmark: bookmark,
        account: account,
        action: action,
        seen: seen,
      );
      if (row != null) rows.add(row);
    }
    final result = List<LiveGuideRow>.unmodifiable(rows);
    channelsReady?.call(result);
    return result;
  }

  Future<LiveGuideRow> hydrate(LiveGuideRow row) async {
    final account = findAccount(row.accountId);
    if (account == null) return row;
    account.action = AccountAction.itv;
    return LiveGuideRow(
      accountId: row.accountId,
      accountName: row.accountName,
      bookmarkId: row.bookmarkId,
      channel: row.channel,
      programmes: await schedule(account, row.channel),
      nativeProvider: row.nativeProvider,
    );
  }

  CatalogueChannel bookmarkChannel(PlaybackBookmark bookmark) =>
      _bookmarkChannel(bookmark);

  bool nativeProvider(Account account) =>
      account.providerSettings['type'] == 'XTREME_API' ||
      account.providerSettings['type'] == 'STALKER_PORTAL';

  LiveGuideRow? bookmarkRow({
    required PlaybackBookmark bookmark,
    required Account? account,
    required AccountAction action,
    required Set<String> seen,
  }) {
    if (account == null || action != AccountAction.itv) return null;
    final key = '${account.dbId ?? ''}|${bookmark.channelId ?? ''}';
    if (!seen.add(key)) return null;
    return LiveGuideRow(
      accountId: account.dbId ?? '',
      accountName: account.accountName,
      bookmarkId: bookmark.dbId ?? '',
      channel: bookmarkChannel(bookmark),
      nativeProvider: nativeProvider(account),
    );
  }

  CatalogueChannel _bookmarkChannel(PlaybackBookmark bookmark) {
    final snapshot = _decodeChannelSnapshot(bookmark.channelJson);
    return CatalogueChannel(
      channelId: _string(snapshot?['channelId'] ?? snapshot?['id']) ??
          bookmark.channelId ??
          '',
      categoryId: _string(snapshot?['categoryId']) ?? bookmark.categoryId,
      name: _nonblank(_string(snapshot?['name'] ?? snapshot?['title'])) ??
          bookmark.channelName ??
          '',
      command: _string(snapshot?['cmd'] ?? snapshot?['command']) ??
          bookmark.command,
      logo: _nonblank(_string(snapshot?['logo'])) ?? bookmark.logo,
      extraJson: _string(snapshot?['extraJson']),
    );
  }

  Map<String, Object?>? _decodeChannelSnapshot(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return {for (final entry in decoded.entries) entry.key.toString(): entry.value};
    } on FormatException {
      return null;
    }
  }

  String? _string(Object? value) => value?.toString();

  String? _nonblank(String? value) =>
      value == null || value.trim().isEmpty ? null : value;

  AccountAction _bookmarkAction(String? mode) {
    final normalized = mode?.trim().toLowerCase();
    return AccountAction.values.firstWhere(
      (action) => action.name == normalized,
      orElse: () => AccountAction.itv,
    );
  }
}
