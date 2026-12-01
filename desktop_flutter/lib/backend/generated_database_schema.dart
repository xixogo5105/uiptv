// GENERATED CODE. DO NOT EDIT.
// Generated from desktop_flutter/assets/db/migrations/0000_baseline.sql by
// tool/generate_configuration_schema.py.
const _generatedDatabaseTableColumnsEncoded = <String, String>{
  'Configuration': 'id playerPath1 playerPath2 playerPath3 defaultPlayerPath filterCategoriesList filterChannelsList pauseFiltering serverPort embeddedPlayer cacheExpiryDays enableThumbnails wideView languageLocale tmdbReadAccessToken filterLockHash uiZoomPercent autoRunServerOnStartup httpsServerEnabled httpsServerPort vlcNetworkCachingMs vlcLiveCachingMs publishedM3uCategoryMode enableVlcHttpUserAgent enableVlcHttpForwardCookies resolveChainAndDeepRedirects webPlaybackProxyEnabled filterLockUnlockDurationMinutes vlcNoVideoTitleShow vlcQuiet vlcHttpReconnect vlcAdaptiveUseAccess vlcVout vlcAvcodecHw lightweightModeEnabled showBookmarkAndAccountCounts themeMode epgEnabled epgPlaybackOnly globalEpgSource epgMappingsJson epgRefreshIntervalHours epgSchedulerIntervalMinutes globalEpgRefreshIntervalHours',
  'Account': 'id accountName username password xtremeCredentialsJson url macAddress macAddressList serialNumber deviceId1 deviceId2 signature epg m3u8Path type serverPortalUrl pinToTop resolveChainAndDeepRedirects webPlaybackProxy httpMethod timezone parentalLock cacheEnabled',
  'AccountInfo': 'id accountId expireDate accountStatus accountBalance tariffName tariffPlan defaultTimezone profileJson passHash parentPasswordHash passwordHash settingsPasswordHash accountPagePasswordHash allowedStbTypesJson allowedStbTypesForLocalRecordingJson preferredStbType',
  'Bookmark': 'id accountName categoryTitle channelId channelName logo cmd serverPortalUrl categoryId accountAction drmType drmLicenseUrl clearKeysJson inputstreamaddon manifestType categoryJson channelJson vodJson seriesJson',
  'Category': 'id categoryId accountId accountType title alias url activeSub censored',
  'Channel': 'id channelId categoryId name number cmd cmd_1 cmd_2 cmd_3 logo censored status hd drmType drmLicenseUrl clearKeysJson inputstreamaddon manifestType extraJson',
  'VodCategory': 'id categoryId accountId accountType title alias url activeSub censored extraJson cachedAt',
  'VodChannel': 'id channelId categoryId accountId name number cmd cmd_1 cmd_2 cmd_3 logo censored status hd drmType drmLicenseUrl clearKeysJson inputstreamaddon manifestType extraJson cachedAt',
  'VodWatchState': 'id accountId categoryId vodId vodName vodCmd vodLogo updatedAt',
  'SeriesCategory': 'id categoryId accountId accountType title alias url activeSub censored extraJson cachedAt',
  'SeriesChannel': 'id channelId categoryId accountId name number cmd cmd_1 cmd_2 cmd_3 logo censored status hd drmType drmLicenseUrl clearKeysJson inputstreamaddon manifestType extraJson cachedAt',
  'SeriesEpisode': 'id accountId categoryId seriesId channelId name cmd logo season episodeNum description releaseDate rating duration extraJson cachedAt',
  'SeriesWatchState': 'id accountId mode categoryId seriesId episodeId episodeName season episodeNum updatedAt source seriesCategorySnapshot seriesChannelSnapshot seriesEpisodeSnapshot',
  'SeriesWatchingNowSnapshot': 'id accountId categoryId seriesId categoryDbId seriesTitle seriesPoster episodesJson updatedAt',
  'BookmarkPlayHistory': 'id accountName accountAction channelId playCount lastPlayedAt snapshotJson',
  'BookmarkCategory': 'id name',
  'BookmarkOrder': 'id bookmark_db_id category_id display_order',
  'PublishedM3uSelection': 'id accountId',
  'PublishedM3uCategorySelection': 'id accountId categoryName selected',
  'PublishedM3uChannelSelection': 'id accountId categoryName channelId selected',
};

final generatedDatabaseTableColumns = {
  for (final entry in _generatedDatabaseTableColumnsEncoded.entries)
    entry.key: entry.value.split(' '),
};
