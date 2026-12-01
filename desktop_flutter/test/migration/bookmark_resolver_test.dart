import 'dart:convert';

import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/bookmark_resolver.dart';
import 'package:desktop_flutter/backend/catalogue_models.dart';
import 'package:test/test.dart';

void main() {
  const resolver = BookmarkResolver();

  test('savedCatalogPolicySurvivesAccountCachingChanges', () {
    final account = _account(cacheEnabled: true);
    const bookmark = BookmarkResolutionInput(
      accountName: 'saved-policy',
      categoryName: 'Sports',
      channelId: 'channel',
      channelName: 'Match',
      command: 'http://stream',
      portalUrl: '',
      categoryId: '',
      categoryJson: '{"catalogCacheEnabledAtSave":false}',
    );
    final result = resolver.resolveBookmark(
      bookmark,
      accounts: {'saved-policy': account},
      loadCachedChannel: (_, _) =>
          fail('Saved no-cache bookmark must not read catalogue rows'),
    );

    expect(
      result.bookmark.categoryJson,
      contains('"catalogCacheEnabledAtSave":false'),
    );
    expect(result.command, 'http://stream');
  });

  test('resolveBookmark_usesSnapshotData_andDefaultsAccountAction', () {
    final account = _account(cacheEnabled: true);
    final bookmark = BookmarkResolutionInput(
      accountName: 'bookmark-acc',
      categoryName: 'Sports',
      channelId: 'ch-1',
      channelName: 'Channel One',
      command: 'cmd',
      portalUrl: 'http://portal',
      categoryId: 'cat-1',
      channelJson: jsonEncode({
        'logo': 'http://img/logo.png',
        'drmType': 'widevine',
        'drmLicenseUrl': 'http://license',
        'clearKeysJson': jsonEncode({'kid': 'key'}),
        'inputstreamaddon': 'inputstream.adaptive',
        'manifestType': 'dash',
      }),
    );
    final result = resolver.resolveBookmark(
      bookmark,
      accounts: {'bookmark-acc': account},
      loadCachedChannel: (_, _) =>
          fail('Complete snapshot should satisfy metadata'),
    );

    expect(result.logo, 'http://img/logo.png');
    expect(result.drmType, 'widevine');
    expect(result.drmLicenseUrl, 'http://license');
    expect(result.clearKeysJson, '{"kid":"key"}');
    expect(result.inputstreamaddon, 'inputstream.adaptive');
    expect(result.manifestType, 'dash');
    expect(result.accountAction, AccountAction.itv);
  });

  test('resolveBookmarkUsesSavedSnapshotWhenCachingIsDisabledAndCatalogRowsAreAbsent', () {
    final account = _account(cacheEnabled: false);
    const bookmark = BookmarkResolutionInput(
      accountName: 'bookmark-no-catalog-cache',
      categoryName: 'Sports',
      channelId: 'channel-8',
      channelName: 'Saved live channel',
      command: 'http://stream.example/channel-8',
      portalUrl: 'http://portal',
      categoryId: 'live-category-id',
      channelJson: '{"logo":"http://img.example/saved-logo.png","drmType":"widevine","drmLicenseUrl":"http://license.example/key"}',
    );
    var lookupCount = 0;
    final result = resolver.resolveBookmark(
      bookmark,
      accounts: {'bookmark-no-catalog-cache': account},
      loadCachedChannel: (_, _) {
        lookupCount++;
        return null;
      },
    );

    expect(result.logo, 'http://img.example/saved-logo.png');
    expect(result.drmType, 'widevine');
    expect(result.drmLicenseUrl, 'http://license.example/key');
    expect(lookupCount, 0);
  });

  test('resolveBookmark_fallsBackToChannelCache_whenSnapshotIsMissing', () {
    final account = _account(cacheEnabled: true);
    final cached = CatalogueChannel(
      channelId: 'ch-9',
      name: 'News One',
      logo: 'http://img/news.png',
      playbackMetadata: (
        drmType: 'widevine',
        drmLicenseUrl: 'http://license',
        clearKeysJson: '{"kid":"key"}',
        inputStreamAddon: 'inputstream.adaptive',
        manifestType: 'hls',
      ),
    );
    const bookmark = BookmarkResolutionInput(
      accountName: 'bookmark-cache',
      categoryName: 'News',
      channelId: 'ch-9',
      channelName: 'News One',
      command: 'cmd',
      portalUrl: 'http://portal',
      categoryId: 'local-category',
    );
    var lookupCount = 0;
    final result = resolver.resolveBookmark(
      bookmark,
      accounts: {'bookmark-cache': account},
      loadCachedChannel: (_, id) {
        lookupCount++;
        return id == 'ch-9' ? cached : null;
      },
    );

    expect(result.logo, 'http://img/news.png');
    expect(result.drmType, 'widevine');
    expect(result.drmLicenseUrl, 'http://license');
    expect(result.clearKeysJson, '{"kid":"key"}');
    expect(result.inputstreamaddon, 'inputstream.adaptive');
    expect(result.manifestType, 'hls');
    expect(result.logo, contains('news'));
    expect(lookupCount, 1);

    const noCacheAtSave = BookmarkResolutionInput(
      accountName: 'bookmark-cache',
      categoryName: 'News',
      channelId: 'ch-9',
      channelName: 'Saved live title',
      command: 'cmd',
      portalUrl: 'http://portal',
      categoryId: '',
      categoryJson: '{"catalogCacheEnabledAtSave":false}',
    );
    final noFallback = resolver.resolveBookmark(
      noCacheAtSave,
      accounts: {'bookmark-cache': account},
      loadCachedChannel: (_, _) =>
          fail('Saved no-cache policy must prevent the fallback'),
    );
    expect(noFallback.logo, anyOf(isNull, isEmpty));
    expect(noFallback.drmType, anyOf(isNull, isEmpty));
  });
}

Account _account({required bool cacheEnabled}) => Account(
  accountName: 'bookmark-cache',
  dbId: 'account-id',
  token: null,
  portalUrl: 'http://test',
  action: AccountAction.itv,
  cacheEnabled: cacheEnabled,
  providerSettings: const {'type': 'M3U8_URL'},
);
