import 'dart:convert';

enum ResolverAccountAction { itv, vod, series }

class ResolverAccount {
  const ResolverAccount({
    required this.accountName,
    required this.dbId,
    required this.action,
    required this.cacheEnabled,
  });

  final String accountName;
  final String? dbId;
  final ResolverAccountAction action;
  final bool cacheEnabled;
}

class ResolverCategory {
  const ResolverCategory({required this.dbId, required this.categoryId});

  final String? dbId;
  final String? categoryId;
}

class ResolverChannel {
  const ResolverChannel({
    this.channelId,
    this.name,
    this.logo,
    this.command,
    this.drmType,
    this.drmLicenseUrl,
    this.manifestType,
  });

  final String? channelId;
  final String? name;
  final String? logo;
  final String? command;
  final String? drmType;
  final String? drmLicenseUrl;
  final String? manifestType;
}

class ResolverBookmark {
  const ResolverBookmark({
    required this.accountName,
    required this.channelId,
    required this.channelName,
    required this.command,
    required this.portalUrl,
    this.categoryId,
    this.accountAction,
    this.seriesJson,
    this.channelJson,
    this.vodJson,
    this.categoryJson,
    this.drmType,
    this.manifestType,
  });

  final String accountName;
  final String channelId;
  final String channelName;
  final String command;
  final String portalUrl;
  final String? categoryId;
  final ResolverAccountAction? accountAction;
  final String? seriesJson;
  final String? channelJson;
  final String? vodJson;
  final String? categoryJson;
  final String? drmType;
  final String? manifestType;
}

class ResolverPlayerResponse {
  const ResolverPlayerResponse(this.url);

  final String url;
}

class PlayerResolverDependencies {
  const PlayerResolverDependencies({
    required this.findBookmark,
    required this.findAccounts,
    required this.loadCategories,
    required this.loadChannels,
    required this.play,
  });

  final ResolverBookmark? Function(String id) findBookmark;
  final Map<String, ResolverAccount> Function() findAccounts;
  final List<ResolverCategory> Function() loadCategories;
  final List<ResolverChannel> Function() loadChannels;
  final ResolverPlayerResponse? Function(
    ResolverAccount account,
    ResolverChannel channel,
    String channelId,
    String seriesParentId,
    String categoryId,
  )
  play;
}

/// Resolves saved player requests from local database IDs and bookmark snapshots.
class PlayerRequestResolver {
  const PlayerRequestResolver();

  ResolverChannel? resolveBookmarkChannel(ResolverBookmark bookmark) {
    ResolverChannel? snapshot;
    final episode = _decodeObject(bookmark.seriesJson);
    if (episode != null) {
      final info = episode['info'];
      snapshot = ResolverChannel(
        channelId: _string(episode['id']),
        name: _string(episode['title']),
        command: _string(episode['cmd']),
        logo: info is Map ? _string(info['movieImage']) : null,
      );
    }
    snapshot ??= _channelFromJson(bookmark.channelJson);
    snapshot ??= _channelFromJson(bookmark.vodJson);

    final legacy = ResolverChannel(
      channelId: bookmark.channelId,
      name: bookmark.channelName,
      command: _decodeBookmarkCommand(bookmark.command),
      drmType: bookmark.drmType,
      manifestType: bookmark.manifestType,
    );
    if (snapshot == null) return legacy;

    final channel = ResolverChannel(
      channelId: _nonblank(snapshot.channelId) ?? legacy.channelId,
      name: snapshot.name,
      logo: snapshot.logo,
      command: snapshot.command,
      drmType: snapshot.drmType,
      drmLicenseUrl: snapshot.drmLicenseUrl,
      manifestType: snapshot.manifestType,
    );
    return mergeRequestChannel(channel, legacy);
  }

  ResolverChannel? mergeRequestChannel(
    ResolverChannel? base,
    ResolverChannel? request,
  ) {
    if (request == null) return base;
    if (base == null) return request;
    return ResolverChannel(
      channelId: base.channelId,
      name: _nonblank(base.name) ?? request.name,
      logo: _nonblank(base.logo) ?? request.logo,
      command: _nonblank(base.command) ?? request.command,
      drmType: _nonblank(base.drmType) ?? request.drmType,
      drmLicenseUrl: _nonblank(base.drmLicenseUrl) ?? request.drmLicenseUrl,
      manifestType: _nonblank(base.manifestType) ?? request.manifestType,
    );
  }

  String resolveSeriesCategoryId(
    ResolverAccount? account,
    String? rawCategoryId, {
    required List<ResolverCategory> categories,
  }) {
    if (account == null || account.action != ResolverAccountAction.series) {
      return '';
    }
    final categoryId = _nonblank(rawCategoryId);
    if (categoryId == null) return '';
    if (!account.cacheEnabled) {
      final prefix = 'live:${account.dbId ?? ''}:';
      return categoryId.startsWith(prefix)
          ? categoryId.substring(prefix.length)
          : categoryId;
    }
    for (final category in categories) {
      if (category.dbId == categoryId && _nonblank(category.categoryId) != null) {
        return category.categoryId!;
      }
    }
    return categoryId;
  }

  String resolveBookmarkSourceCategoryId(
    ResolverAccount? account,
    ResolverBookmark bookmark,
  ) {
    final source = _decodeObject(bookmark.categoryJson);
    final sourceDbId = source == null ? null : _string(source['dbId']);
    final sourceProviderId = source == null ? null : _string(source['categoryId']);
    if (account?.action == ResolverAccountAction.series &&
        _nonblank(sourceProviderId) != null) {
      return sourceProviderId!;
    }
    if (account != null && !account.cacheEnabled) {
      if (account.action != ResolverAccountAction.series ||
          _nonblank(sourceDbId) == null) {
        return '';
      }
      final prefix = 'live:${account.dbId ?? ''}:';
      return sourceDbId!.startsWith(prefix)
          ? sourceDbId.substring(prefix.length)
          : '';
    }
    final sourceId = _nonblank(sourceDbId) ??
        _nonblank(sourceProviderId) ??
        _nonblank(bookmark.categoryId);
    return resolveSeriesCategoryId(account, sourceId, categories: const []);
  }

  ResolverPlayerResponse? resolveBookmarkPlayback({
    required String bookmarkId,
    required String mode,
    required String seriesParentId,
    required PlayerResolverDependencies dependencies,
  }) {
    final bookmark = dependencies.findBookmark(bookmarkId);
    if (bookmark == null) return null;
    final account = dependencies.findAccounts()[bookmark.accountName];
    if (account == null) return null;
    final action = bookmark.accountAction ??
        _resolveMode(mode, account.action);
    final playbackAccount = ResolverAccount(
      accountName: account.accountName,
      dbId: account.dbId,
      action: action,
      cacheEnabled: account.cacheEnabled,
    );
    final channel = resolveBookmarkChannel(bookmark);
    if (channel == null) return null;
    final categoryId = resolveBookmarkSourceCategoryId(
      playbackAccount,
      bookmark,
    );
    return dependencies.play(
      playbackAccount,
      channel,
      bookmark.channelId,
      seriesParentId,
      categoryId,
    );
  }

  ResolverAccountAction _resolveMode(
    String mode,
    ResolverAccountAction fallback,
  ) {
    final normalized = mode.trim().toLowerCase();
    if (normalized.isEmpty) return fallback;
    for (final action in ResolverAccountAction.values) {
      if (action.name == normalized) return action;
    }
    return ResolverAccountAction.itv;
  }

  ResolverChannel? _channelFromJson(String? raw) {
    final json = _decodeObject(raw);
    if (json == null) return null;
    return ResolverChannel(
      channelId: _string(json['channelId'] ?? json['id']),
      name: _string(json['name'] ?? json['title']),
      logo: _string(json['logo']),
      command: _string(json['cmd'] ?? json['command']),
      drmType: _string(json['drmType']),
      drmLicenseUrl: _string(json['drmLicenseUrl']),
      manifestType: _string(json['manifestType']),
    );
  }

  Map<String, Object?>? _decodeObject(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return {for (final entry in decoded.entries) entry.key.toString(): entry.value};
    } on FormatException {
      return null;
    }
  }

  String? _nonblank(String? value) =>
      value == null || value.trim().isEmpty ? null : value;

  String? _string(Object? value) => value?.toString();

  String _decodeBookmarkCommand(String value) {
    if (value.trim().isEmpty) return value;
    try {
      return Uri.decodeQueryComponent(value);
    } on FormatException {
      return value;
    }
  }
}

Map<String, Object?> resolverJson(String source) =>
    jsonDecode(source) as Map<String, Object?>;
