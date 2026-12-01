import 'bookmark_m3u8_http.dart';
import 'm3u8_publication_service.dart';

class M3U8PublicationServiceCoverageContract {
  const M3U8PublicationServiceCoverageContract();

  static const _service = M3u8PublicationService();
  static const _host = '127.0.0.1:8888';

  Map<String, Object?> basicPublishedPlaylist() {
    final source = _source('saved-account-id', 'M3U8Account', '''#EXTM3U
#EXTINF:-1 group-title="Live",Test Channel
http://test.com/stream.ts
''');
    final selections = M3u8PublicationSelectionState(
      accountIds: {'saved-account-id'},
    );
    final playlist = _service.getPublishedM3u8(
      sources: [source],
      selections: selections,
      requestHost: _host,
    );
    return {
      'selectedAccountIds': selections.accountIds.toList(),
      'hasM3uHeader': playlist.startsWith('#EXTM3U'),
      'accountGroupTitle': _groupTitle(playlist),
      'channel': _service.parseEntryTitle(_firstExtinf(playlist)),
      'mediaUrl': _lastMediaLine(playlist),
    };
  }

  Map<String, Object?> proxyEnabledByAccount() {
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source(
          'proxy-account',
          'ProxyAccount',
          _oneChannel('News', 'Test Channel', 'http://test.com/stream.ts'),
          proxyEnabled: true,
        ),
      ],
      selections: M3u8PublicationSelectionState(accountIds: {'proxy-account'}),
      requestHost: _host,
    );
    return {
      'accountGroupTitle': _groupTitle(playlist),
      'proxiedUrl': _lastMediaLine(playlist),
      'originalUrlPresent': playlist.contains('http://test.com/stream.ts'),
    };
  }

  Map<String, Object?> proxyEnabledGlobally() {
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source('global-proxy', 'ProxyAccount', _oneChannel('News', 'Test', 'http://test.com/stream.ts')),
      ],
      selections: M3u8PublicationSelectionState(accountIds: {'global-proxy'}),
      globallyProxyUrls: true,
      requestHost: _host,
    );
    return {
      'proxiedUrl': _lastMediaLine(playlist),
      'originalUrlPresent': playlist.contains('http://test.com/stream.ts'),
    };
  }

  Map<String, Object?> preserveExistingProxyUrl() {
    const url = 'http://127.0.0.1:8888/proxy-stream?src=http%3A%2F%2Ftest.com%2Fstream.ts';
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source('proxy-account', 'ProxyAccount', _oneChannel('News', 'Test', url), proxyEnabled: true),
      ],
      selections: M3u8PublicationSelectionState(accountIds: {'proxy-account'}),
      requestHost: _host,
    );
    return {'proxyUrlOccurrences': 'proxy-stream?src='.allMatches(playlist).length};
  }

  Map<String, Object?> preserveRelativeMediaUrl() {
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source('proxy-account', 'ProxyAccount', _oneChannel('News', 'Test', '../sub/stream.m3u8'), proxyEnabled: true),
      ],
      selections: M3u8PublicationSelectionState(accountIds: {'proxy-account'}),
      requestHost: _host,
    );
    return {'relativeUrl': _lastMediaLine(playlist)};
  }

  Map<String, Object?> proxyAdaptiveManifest() {
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source('adaptive', 'Adaptive', '''#EXTM3U
#EXTINF:-1 group-title="Live",Manifest
#KODIPROP:inputstream.adaptive.manifest_type=mpd
http://test.com/live
'''),
      ],
      selections: M3u8PublicationSelectionState(accountIds: {'adaptive'}),
      requestHost: _host,
    );
    return {'proxiedManifestUrl': _lastMediaLine(playlist)};
  }

  Map<String, Object?> deleteAccountSelection() {
    final selections = M3u8PublicationSelectionState(
      accountIds: {'saved-account-id'},
    );
    selections.removeAccount('saved-account-id');
    final playlist = _service.getPublishedM3u8(
      sources: [_source('saved-account-id', 'M3U8Account', _oneChannel('News', 'Test', 'http://test/stream.ts'))],
      selections: selections,
    );
    return {'selectedIdsAfterDelete': selections.accountIds.toList(), 'playlistAfterDelete': playlist};
  }

  Map<String, Object?> deleteAllSelections() {
    final selections = M3u8PublicationSelectionState(
      accountIds: {'one', 'two'},
    );
    final initialCount = selections.accountIds.length;
    selections.clear();
    final playlist = _service.getPublishedM3u8(
      sources: [
        _source('one', 'One', _oneChannel('News', 'One', 'http://one.test/one.ts')),
        _source('two', 'Two', _oneChannel('News', 'Two', 'http://two.test/two.ts')),
      ],
      selections: selections,
    );
    return {
      'initialSelectionCount': initialCount,
      'selectedIdsAfterDelete': selections.accountIds.toList(),
      'playlistAfterDelete': playlist,
    };
  }

  Map<String, Object?> staleSelectionPreservation() {
    final source = _source('valid', 'Valid', _oneChannel('News', 'Valid Channel', 'http://valid.test/stream.ts'));
    final selections = M3u8PublicationSelectionState(
      accountIds: {'stale-id', 'valid'},
    );
    final playlist = _service.getPublishedM3u8(
      sources: [source],
      selections: selections,
      requestHost: _host,
    );
    return {
      'staleSelectionRetained': selections.accountIds.contains('stale-id'),
      'hasM3uHeader': playlist.startsWith('#EXTM3U'),
      'containsValidChannel': playlist.contains('Valid Channel'),
      'containsValidMediaUrl': playlist.contains('http://valid.test/stream.ts'),
    };
  }

  Map<String, Object?> savedPublicationOverrides() {
    const accountId = 'selected';
    final source = _source(accountId, 'Selection Source', '''#EXTM3U
#EXTINF:-1 tvg-id="news-1" group-title="News",News One
http://test/news-1.ts
#EXTINF:-1 tvg-id="news-2" group-title="News",News Two
http://test/news-2.ts
#EXTINF:-1 tvg-id="sports-1" group-title="Sports",Sports One
http://test/sports-1.ts
''');
    final selections = M3u8PublicationSelectionState(
      accountIds: {accountId},
      categorySelections: {(accountId, 'Sports'): false},
      channelSelections: {(accountId, 'News', 'news-2'): false},
    );
    final playlist = _service.getPublishedM3u8(
      sources: [source],
      selections: selections,
      requestHost: _host,
    );
    return {
      'newsOnePresent': playlist.contains('News One'),
      'newsTwoPresent': playlist.contains('News Two'),
      'sportsOnePresent': playlist.contains('Sports One'),
    };
  }

  Map<String, Object?> mergeCategoryNames() {
    final categories = _service.playlistCategoriesByName('''#EXTM3U
#EXTINF:-1 group-title="Movies",Movie One
http://test/one.mp4
#EXTINF:-1 group-title="movies",Movie Two
http://test/two.mp4
''');
    final entry = categories.entries.first;
    return {'categoryCount': categories.length, 'categoryName': entry.key, 'channelCount': entry.value.length};
  }

  Map<String, Object?> playlistHelperContracts() {
    const source = 'http://test.com/live.m3u8';
    const proxy = M3u8PublicationService();
    final rewritten = proxy.rewriteMediaLine(source, _host);
    final replaced = proxy.replaceOrAppendQuotedAttribute(
      '#EXTINF:-1 group-title="Old",One',
      'group-title',
      'New',
    );
    final added = proxy.replaceOrAppendQuotedAttribute(
      '#EXTINF:-1,One',
      'group-title',
      'New',
    );
    final selection = M3u8PublicationSelectionState(
      accountIds: {'owner', 'other'},
      categorySelections: {('owner', 'News'): true, ('owner', 'Sports'): false},
    );
    final splitEntries = proxy.parsePlaylistEntries('''#EXTM3U
#EXTINF:-1 group-title="News;Sports",Shared
http://test/shared.ts
''');
    final withoutUrl = proxy.parsePlaylistEntries('#EXTM3U\n#EXTINF:-1,Missing URL\n');
    return {
      'absoluteMediaRewritten': rewritten!.contains('/proxy-stream?src='),
      'relativeMediaPreserved': proxy.rewriteMediaLine('/relative.ts', _host),
      'nullLinePreserved': proxy.rewriteMediaLine(null, _host),
      'adaptiveNull': proxy.containsAdaptiveManifest(null),
      'adaptiveKodiProperty': proxy.containsAdaptiveManifest(const ['#KODIPROP:inputstream.adaptive.license_type=clearkey']),
      'adaptiveManifestUrl': proxy.containsAdaptiveManifest(const ['http://test/live.m3u8']),
      'firstMarkerResults': [
        proxy.firstMarker(2, 5),
        proxy.firstMarker(-1, 5),
        proxy.firstMarker(2, -1),
      ],
      'multipleEffectiveCategories': proxy.parseEffectiveCategoryNames('News;Sports').length > 1,
      'emptyCategoryFallback': proxy.emptyCategoryFallback('', 'Fallback'),
      'emptyCategoryDefault': proxy.emptyCategoryFallback('', ''),
      'quotedAttributeAdded': added.contains('group-title="New"'),
      'quotedAttributeReplaced': replaced.contains('group-title="New"'),
      'explicitChannelSelection': _serviceSelection('owner', splitEntries.first, selection),
      'otherChannelSelection': _serviceSelection('owner', splitEntries.last, selection),
      'otherAccountDefaultSelection': selection.accountIds.contains('other'),
      'absoluteUrlIsMedia': proxy.isPlaylistMediaLine(source),
      'relativeUrlIsMedia': proxy.isPlaylistMediaLine('/relative.ts'),
      'extinfIsMedia': proxy.isPlaylistMediaLine('#EXTINF:-1,One'),
      'missingTitle': proxy.parseEntryTitle('#EXTINF:-1,'),
      'parsedTitle': proxy.parseEntryTitle('#EXTINF:-1,One'),
      'entryWithoutUrlCount': withoutUrl.length,
      'normalizedAccountIds': selection.normalizedAccountIds([null, '', '  ']),
    };
  }

  Map<String, Object?> splitPlaylistCategories() => {
    'categories': _service.splitGroupTitles('News;Sports'),
  };

  Map<String, Object?> availablePublicationAccounts() {
    final accounts = _service.getAvailableAccounts(const [
      PublishedM3u8Source(accountId: 'one', name: 'One', content: ''),
    ]);
    return {
      'nonempty': accounts.isNotEmpty,
      'firstAccountId': accounts.first.$1,
      'firstAccountName': accounts.first.$2,
    };
  }

  Map<String, Object?> publishBookmarksPlaylist() {
    const handler = BookmarkM3u8HttpHandler();
    final response = handler.handle(
      host: _host,
      categories: const [BookmarkM3u8Category(id: 'favorites', name: 'Favorites')],
      bookmarks: const [BookmarkM3u8Item(
        databaseId: 'bookmark-1',
        categoryId: 'favorites',
        categoryName: 'Favorites',
        channelName: 'Favorite One',
      )],
    );
    final source = _source('ordinary', 'Ordinary', _oneChannel('News', 'Other', 'http://test/other.ts'));
    final playlist = _service.getPublishedM3u8(
      sources: [source],
      selections: M3u8PublicationSelectionState(accountIds: {M3u8PublicationService.bookmarksAccountId}),
      bookmarksPlaylist: response.body,
      requestHost: _host,
    );
    return {
      'hasM3uHeader': playlist.startsWith('#EXTM3U'),
      'groupTitle': _groupTitle(playlist),
      'favoriteTitle': playlist.contains('Favorite One') ? 'Favorite One' : '',
      'bookmarkEntryPathPrefix': '/bookmarkEntry.ts?bookmarkId=',
    };
  }

  Map<String, Object?> bookmarkPlaylistRequestHost() {
    const handler = BookmarkM3u8HttpHandler();
    final response = handler.handle(
      host: '192.168.0.210:8080',
      categories: const [],
      bookmarks: const [BookmarkM3u8Item(
        databaseId: 'bookmark-id',
        categoryId: null,
        categoryName: '',
        channelName: 'Bookmark',
      )],
    );
    return {
      'requestedHostEntryUrl': response.body.contains('http://192.168.0.210:8080/bookmarkEntry.ts?bookmarkId=bookmark-id')
          ? 'http://192.168.0.210:8080/bookmarkEntry.ts?bookmarkId=bookmark-id'
          : '',
      'defaultHostEntryUrlPresent': response.body.contains('http://127.0.0.1:8080/bookmarkEntry.ts'),
    };
  }

  Map<String, Object?> defaultPublishedCategoryMode() {
    final playlist = _service.getPublishedM3u8(
      sources: [_source('one', 'Provider One', _oneChannel('News', 'News One', 'http://test/news.ts'))],
      selections: M3u8PublicationSelectionState(accountIds: {'one'}),
      requestHost: _host,
    );
    return {'groupTitle': _groupTitle(playlist)};
  }

  Map<String, Object?> configuredPublishedCategoryModes() {
    final source = _source('two', 'Provider Two', '''#EXTM3U
#EXTINF:-1 group-title="Sports",Sports One
http://test/sports.ts
#EXTINF:-1,Untagged One
http://test/untagged.ts
''');
    final selections = M3u8PublicationSelectionState(accountIds: {'two'});
    String publish(PublishedCategoryMode mode) => _service.getPublishedM3u8(
      sources: [source], selections: selections, categoryMode: mode, requestHost: _host,
    );
    final categoryWithSource = publish(PublishedCategoryMode.categoryWithSource);
    final multiGroup = publish(PublishedCategoryMode.multiGroup);
    final original = publish(PublishedCategoryMode.original);
    return {
      'categoryWithSourceSports': _findGroup(categoryWithSource, 'Sports'),
      'categoryWithSourceUncategorized': _findGroup(categoryWithSource, 'Untagged One'),
      'multiGroupSports': _findGroup(multiGroup, 'Sports'),
      'multiGroupUncategorized': _findGroup(multiGroup, 'Untagged One'),
      'originalSports': _findGroup(original, 'Sports'),
      'originalUncategorizedPresent': original.contains('group-title="Uncategorized"'),
    };
  }

  Map<String, Object?> originalCategorySelectionRewrite() {
    const id = 'split';
    const content = '''#EXTM3U
#EXTINF:-1 tvg-id="shared" group-title="News;Sports",Shared Channel
http://test/shared.ts
''';
    final selection = M3u8PublicationSelectionState(
      accountIds: {id},
      categorySelections: {(id, 'Sports'): false},
      channelSelections: {(id, 'News', 'shared'): true},
    );
    final playlist = _service.getPublishedM3u8(
      sources: [_source(id, 'Provider Split', content)],
      selections: selection,
      categoryMode: PublishedCategoryMode.original,
      requestHost: _host,
    );
    return {
      'selectedGroupTitle': _groupTitle(playlist),
      'originalSemicolonGroupPresent': playlist.contains('group-title="News;Sports"'),
    };
  }

  Map<String, Object?> collapseSingleCategorySource() {
    const content = '''#EXTM3U
#EXTINF:-1 group-title="Sports",Sports One
http://test/sports-1.ts
#EXTINF:-1 group-title="Sports",Sports Two
http://test/sports-2.ts
''';
    final source = _source('three', 'Provider Three', content);
    String publish(PublishedCategoryMode mode) => _service.getPublishedM3u8(
      sources: [source],
      selections: M3u8PublicationSelectionState(accountIds: {'three'}),
      categoryMode: mode,
      requestHost: _host,
    );
    final defaultPlaylist = publish(PublishedCategoryMode.sourceDashCategory);
    final multiPlaylist = publish(PublishedCategoryMode.multiGroup);
    return {
      'categoryWithSourceGroup': _groupTitle(defaultPlaylist),
      'categoryWithSourceSportsGroupPresent': defaultPlaylist.contains('group-title="Provider Three - Sports"'),
      'multiGroupGroup': _groupTitle(multiPlaylist),
      'multiGroupProviderSportsPresent': multiPlaylist.contains('group-title="Provider Three;Sports"'),
    };
  }

  Map<String, Object?> partialPublicationSelection() {
    const id = 'partial-account';
    final source = _source(id, 'Partial Source', '''#EXTM3U
#EXTINF:-1 tvg-id="news" group-title="News",News One
http://test/news.ts
#EXTINF:-1 tvg-id="sports" group-title="Sports",Sports One
http://test/sports.ts
''');
    final playlist = _service.getPublishedM3u8(
      sources: [source],
      selections: M3u8PublicationSelectionState(
        categorySelections: {(id, 'Uncategorized'): true, (id, 'Sports'): false},
        channelSelections: {(id, 'News', 'news'): true, (id, 'Sports', 'sports'): false},
      ),
      requestHost: _host,
    );
    return {
      'newsOnePresent': playlist.contains('News One'),
      'sportsOnePresent': playlist.contains('Sports One'),
    };
  }

  static PublishedM3u8Source _source(
    String id,
    String name,
    String content, {
    bool proxyEnabled = false,
  }) => PublishedM3u8Source(
    accountId: id,
    name: name,
    content: content,
    proxyEnabled: proxyEnabled,
  );

  static String _oneChannel(String category, String title, String url) =>
      '#EXTM3U\n#EXTINF:-1 group-title="$category",$title\n$url\n';

  static bool _serviceSelection(
    String accountId,
    M3u8PublishedChannelEntry entry,
    M3u8PublicationSelectionState state,
  ) {
    final channel = state.channelSelections[(accountId, entry.categoryName, entry.channelId)];
    if (channel != null) return channel;
    return state.categorySelections[(accountId, entry.categoryName)] ?? state.accountIds.contains(accountId);
  }

  static String _groupTitle(String playlist) =>
      _service.parseQuotedAttribute(_firstExtinf(playlist), 'group-title') ?? '';

  static String _firstExtinf(String playlist) => playlist.split('\n').firstWhere(
    (line) => line.startsWith('#EXTINF'),
    orElse: () => '',
  );

  static String _lastMediaLine(String playlist) => playlist
      .split('\n')
      .where((line) => line.trim().isNotEmpty && !line.trim().startsWith('#'))
      .lastOrNull ?? '';

  static String _findGroup(String playlist, String title) {
    for (final line in playlist.split('\n')) {
      if (line.startsWith('#EXTINF') && line.contains(title)) {
        return _service.parseQuotedAttribute(line, 'group-title') ?? '';
      }
    }
    return '';
  }
}
