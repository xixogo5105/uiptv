import 'dart:convert';

import 'package:http/http.dart' as http;

import 'account_media_context.dart';
import 'sqlite_database.dart';
import 'xtreme_catalogue.dart';
import 'xtreme_credentials.dart';

typedef StalkerEpisodeReload = Future<List<Map<String, Object?>>> Function({
  required String accountId,
  required String categoryId,
  required String seriesId,
});

/// Fetches fresh series episodes for Watching Now and replaces their cache.
class DesktopWatchingNowEpisodeReloadService {
  DesktopWatchingNowEpisodeReloadService({
    required this.database,
    required this.client,
    this.stalkerReload,
    this.catalogue = const XtremeCatalogue(),
    this.credentials = const XtremeCredentials(),
  });

  final SqliteDatabase database;
  final http.Client client;
  final StalkerEpisodeReload? stalkerReload;
  final XtremeCatalogue catalogue;
  final XtremeCredentials credentials;

  Future<List<Map<String, Object?>>> reload({
    required String accountId,
    required String categoryId,
    required String seriesId,
  }) async {
    final rows = database.query(
      'SELECT id, accountName, type, url, m3u8Path, username, password, '
      'xtremeCredentialsJson, cacheEnabled FROM Account WHERE id = ? LIMIT 1',
      [int.tryParse(accountId) ?? -1],
    );
    if (rows.isEmpty) throw StateError('Watching account not found');
    final row = rows.single;
    if ('${row['type'] ?? ''}' == 'STALKER_PORTAL') {
      final reloadStalker = stalkerReload;
      if (reloadStalker == null) {
        throw UnsupportedError('Stalker episode reload is unavailable');
      }
      return reloadStalker(
        accountId: accountId,
        categoryId: categoryId,
        seriesId: seriesId,
      );
    }
    if ('${row['type'] ?? ''}' != 'XTREME_API') {
      throw UnsupportedError('Provider episode reload is unavailable');
    }
    final entries = credentials.parse('${row['xtremeCredentialsJson'] ?? ''}');
    final selected = credentials.resolveDefault(entries);
    final username = selected?.username ?? '${row['username'] ?? ''}'.trim();
    final password = selected?.password ?? '${row['password'] ?? ''}';
    if (username.isEmpty || password.trim().isEmpty) {
      throw StateError('Xtream account has no credentials');
    }
    final account = Account(
      accountName: '${row['accountName'] ?? ''}',
      dbId: accountId,
      token: null,
      portalUrl: '${row['url'] ?? ''}',
      action: AccountAction.series,
      cacheEnabled: '${row['cacheEnabled'] ?? '1'}' != '0',
      providerSettings: {
        'type': 'XTREME_API',
        'url': '${row['url'] ?? ''}',
        'm3u8Path': '${row['m3u8Path'] ?? ''}',
        'username': username,
        'password': password,
      },
    );
    List<Map<String, Object?>> episodes;
    try {
      episodes = await catalogue.episodeRows(account, seriesId, client);
    } on Object {
      episodes = const [];
    }
    if (episodes.isEmpty && account.cacheEnabled) {
      final cached = database.query(
        'SELECT channelId, name, cmd, logo, season, episodeNum, description, '
        'releaseDate, rating, duration, extraJson FROM SeriesEpisode '
        'WHERE accountId = ? AND seriesId = ? AND categoryId = ? ORDER BY '
        'CAST(season AS INTEGER), CAST(episodeNum AS INTEGER), id',
        [accountId, seriesId, categoryId],
      );
      return [for (final row in cached) Map<String, Object?>.from(row)];
    }
    if (episodes.isEmpty) return const [];
    if (account.cacheEnabled) {
      database.transaction(() {
        database.execute(
          'DELETE FROM SeriesEpisode WHERE accountId = ? AND seriesId = ? '
          'AND categoryId = ?',
          [accountId, seriesId, categoryId],
        );
        for (final episode in episodes) {
          database.execute(
            'INSERT INTO SeriesEpisode(accountId, categoryId, seriesId, '
            'channelId, name, cmd, logo, season, episodeNum, description, '
            'releaseDate, rating, duration, extraJson, cachedAt) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              accountId,
              categoryId,
              seriesId,
              episode['channelId'],
              episode['name'],
              episode['cmd'],
              episode['logo'],
              episode['season'],
              episode['episodeNum'],
              episode['description'],
              episode['releaseDate'],
              episode['rating'],
              episode['duration'],
              episode['extraJson'] ?? jsonEncode(const <String, Object?>{}),
              DateTime.now().millisecondsSinceEpoch,
            ],
          );
        }
      });
    }
    return episodes;
  }
}
