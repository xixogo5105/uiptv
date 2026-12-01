import 'dart:convert';

import 'account_media_context.dart';
import 'catalogue_models.dart';
import 'sqlite_database.dart';

class BookmarkResolutionInput {
  const BookmarkResolutionInput({
    required this.accountName,
    required this.categoryName,
    required this.channelId,
    required this.channelName,
    required this.command,
    required this.portalUrl,
    required this.categoryId,
    this.categoryJson,
    this.channelJson,
    this.accountAction,
    this.logo,
    this.drmType,
    this.drmLicenseUrl,
    this.clearKeysJson,
    this.inputstreamaddon,
    this.manifestType,
  });

  final String accountName;
  final String categoryName;
  final String channelId;
  final String channelName;
  final String command;
  final String portalUrl;
  final String categoryId;
  final String? categoryJson;
  final String? channelJson;
  final AccountAction? accountAction;
  final String? logo;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? clearKeysJson;
  final String? inputstreamaddon;
  final String? manifestType;
}

class BookmarkResolutionResult {
  const BookmarkResolutionResult({
    required this.bookmark,
    required this.account,
    required this.accountAction,
    required this.logo,
    required this.drmType,
    required this.drmLicenseUrl,
    required this.clearKeysJson,
    required this.inputstreamaddon,
    required this.manifestType,
    required this.command,
  });

  final BookmarkResolutionInput bookmark;
  final Account? account;
  final AccountAction accountAction;
  final String? logo;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? clearKeysJson;
  final String? inputstreamaddon;
  final String? manifestType;
  final String command;
}

class BookmarkResolver {
  const BookmarkResolver();

  BookmarkResolutionResult resolveBookmark(
    BookmarkResolutionInput bookmark, {
    required Map<String, Account> accounts,
    required CatalogueChannel? Function(Account account, String channelId)
    loadCachedChannel,
  }) {
    final account = accounts[bookmark.accountName];
    final snapshot = _snapshot(bookmark.channelJson);
    var logo = _firstValue(bookmark.logo, _text(snapshot, const ['logo']));
    var drmType = _firstValue(
      bookmark.drmType,
      _text(snapshot, const ['drmType', 'drm_type']),
    );
    var drmLicenseUrl = _firstValue(
      bookmark.drmLicenseUrl,
      _text(snapshot, const ['drmLicenseUrl', 'drm_license_url']),
    );
    var clearKeysJson = _firstValue(
      bookmark.clearKeysJson,
      _text(snapshot, const ['clearKeysJson', 'clear_keys']),
    );
    var inputstreamaddon = _firstValue(
      bookmark.inputstreamaddon,
      _text(snapshot, const [
        'inputstreamaddon',
        'inputStreamAddon',
        'inputstreamAddon',
      ]),
    );
    var manifestType = _firstValue(
      bookmark.manifestType,
      _text(snapshot, const ['manifestType', 'manifest_type']),
    );

    if (_allowsCatalogFallback(bookmark.categoryJson) &&
        account != null &&
        account.cacheEnabled &&
        _needsMetadata(
          logo,
          drmType,
          drmLicenseUrl,
          clearKeysJson,
          inputstreamaddon,
          manifestType,
        )) {
      final cached = loadCachedChannel(account, bookmark.channelId);
      if (cached != null) {
        final metadata = cached.playbackMetadata;
        logo = _firstValue(logo, cached.logo);
        drmType = _firstValue(drmType, metadata?.drmType);
        drmLicenseUrl = _firstValue(drmLicenseUrl, metadata?.drmLicenseUrl);
        clearKeysJson = _firstValue(clearKeysJson, metadata?.clearKeysJson);
        inputstreamaddon = _firstValue(
          inputstreamaddon,
          metadata?.inputStreamAddon,
        );
        manifestType = _firstValue(manifestType, metadata?.manifestType);
      }
    }

    return BookmarkResolutionResult(
      bookmark: bookmark,
      account: account,
      accountAction:
          bookmark.accountAction ?? account?.action ?? AccountAction.itv,
      logo: logo,
      drmType: drmType,
      drmLicenseUrl: drmLicenseUrl,
      clearKeysJson: clearKeysJson,
      inputstreamaddon: inputstreamaddon,
      manifestType: manifestType,
      command: bookmark.command,
    );
  }
}

/// Resolves saved bookmark snapshots and Java-compatible cache fallbacks from
/// the persistent desktop database.
class SqliteBookmarkResolutionService {
  const SqliteBookmarkResolutionService({required this.database});

  final SqliteDatabase database;

  List<Map<String, Object?>> resolveRows(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return const [];
    final accountsByName = <String, Account>{};
    for (final row in database.query(
      'SELECT id, accountName, type, url, serverPortalUrl, cacheEnabled '
      'FROM Account',
    )) {
      final name = '${row['accountName'] ?? ''}';
      accountsByName[name] = Account(
        accountName: name,
        dbId: '${row['id'] ?? ''}',
        token: null,
        portalUrl: '${row['serverPortalUrl'] ?? row['url'] ?? ''}',
        action: AccountAction.itv,
        cacheEnabled: _asBool(row['cacheEnabled'], fallback: true),
        providerSettings: {
          'type': '${row['type'] ?? ''}',
          'url': '${row['url'] ?? ''}',
        },
      );
    }
    return [for (final row in rows) _resolveRow(row, accountsByName)];
  }

  Map<String, Object?> _resolveRow(
    Map<String, Object?> row,
    Map<String, Account> accountsByName,
  ) {
    final action = _accountAction(row['accountAction']);
    final account = accountsByName['${row['accountName'] ?? ''}'];
    if (account != null) account.action = action;
    final input = BookmarkResolutionInput(
      accountName: '${row['accountName'] ?? ''}',
      categoryName: '${row['categoryTitle'] ?? ''}',
      channelId: '${row['channelId'] ?? ''}',
      channelName: '${row['channelName'] ?? ''}',
      command: '${row['cmd'] ?? ''}',
      portalUrl: '${row['serverPortalUrl'] ?? ''}',
      categoryId: '${row['sourceCategoryId'] ?? ''}',
      categoryJson: '${row['categoryJson'] ?? ''}',
      channelJson: '${row['channelJson'] ?? ''}',
      accountAction: action,
      logo: '${row['logo'] ?? ''}',
      drmType: '${row['drmType'] ?? ''}',
      drmLicenseUrl: '${row['drmLicenseUrl'] ?? ''}',
      clearKeysJson: '${row['clearKeysJson'] ?? ''}',
      inputstreamaddon: '${row['inputstreamaddon'] ?? ''}',
      manifestType: '${row['manifestType'] ?? ''}',
    );
    final result = const BookmarkResolver().resolveBookmark(
      input,
      accounts: accountsByName,
      loadCachedChannel: _loadCachedChannel,
    );
    return {
      ...row,
      'accountAction': result.accountAction.name,
      'logo': result.logo ?? '',
      'drmType': result.drmType ?? '',
      'drmLicenseUrl': result.drmLicenseUrl ?? '',
      'clearKeysJson': result.clearKeysJson ?? '',
      'inputstreamaddon': result.inputstreamaddon ?? '',
      'manifestType': result.manifestType ?? '',
    };
  }

  CatalogueChannel? _loadCachedChannel(Account account, String channelId) {
    final accountId = account.dbId;
    if (accountId == null || accountId.isEmpty || channelId.trim().isEmpty) {
      return null;
    }
    final rows = database.query(
      'SELECT c.channelId, c.name, c.cmd, c.logo, c.drmType, c.drmLicenseUrl, '
      'c.clearKeysJson, c.inputstreamaddon, c.manifestType FROM Channel c '
      'JOIN Category cat ON cat.id = c.categoryId '
      'WHERE cat.accountId = ? AND c.channelId = ? ORDER BY c.id LIMIT 1',
      [accountId, channelId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return CatalogueChannel(
      channelId: '${row['channelId'] ?? ''}',
      name: '${row['name'] ?? ''}',
      command: '${row['cmd'] ?? ''}',
      logo: '${row['logo'] ?? ''}',
      playbackMetadata: (
        drmType: '${row['drmType'] ?? ''}',
        drmLicenseUrl: '${row['drmLicenseUrl'] ?? ''}',
        clearKeysJson: '${row['clearKeysJson'] ?? ''}',
        inputStreamAddon: '${row['inputstreamaddon'] ?? ''}',
        manifestType: '${row['manifestType'] ?? ''}',
      ),
    );
  }

  AccountAction _accountAction(Object? value) =>
      switch ('${value ?? ''}'.toLowerCase()) {
        'vod' => AccountAction.vod,
        'series' => AccountAction.series,
        _ => AccountAction.itv,
      };

  bool _asBool(Object? value, {required bool fallback}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      return switch (value.trim().toLowerCase()) {
        '1' || 'true' || 'yes' || 'on' => true,
        '0' || 'false' || 'no' || 'off' => false,
        _ => fallback,
      };
    }
    return fallback;
  }
}

Map<String, Object?> decodeBookmarkSnapshot(String source) =>
    jsonDecode(source) as Map<String, Object?>;

Map<String, Object?> _snapshot(String? source) {
  if (source == null || source.trim().isEmpty) return const {};
  try {
    return decodeBookmarkSnapshot(source);
  } on FormatException {
    return const {};
  } on TypeError {
    return const {};
  }
}

String? _text(Map<String, Object?> values, List<String> names) {
  for (final name in names) {
    final value = values[name];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return null;
}

String? _firstValue(String? saved, String? fallback) =>
    saved != null && saved.trim().isNotEmpty
    ? saved
    : fallback != null && fallback.trim().isNotEmpty
    ? fallback
    : null;

bool _allowsCatalogFallback(String? categoryJson) {
  if (categoryJson == null || categoryJson.trim().isEmpty) return true;
  try {
    final value = jsonDecode(categoryJson);
    if (value is! Map<String, Object?>) return true;
    final policy = value['catalogCacheEnabledAtSave'];
    if (policy is bool) return policy;
    if (policy is String) return policy.trim().toLowerCase() != 'false';
    return true;
  } on FormatException {
    return true;
  } on TypeError {
    return true;
  }
}

bool _needsMetadata(
  String? logo,
  String? drmType,
  String? drmLicenseUrl,
  String? clearKeysJson,
  String? inputstreamaddon,
  String? manifestType,
) => [
  logo,
  drmType,
  drmLicenseUrl,
  clearKeysJson,
  inputstreamaddon,
  manifestType,
].any((value) => value == null || value.trim().isEmpty);
