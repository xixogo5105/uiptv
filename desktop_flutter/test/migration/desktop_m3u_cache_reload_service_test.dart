import 'dart:io';

import 'package:desktop_flutter/backend/desktop_m3u_cache_reload_service.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore accounts;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('m3u-cache-reload-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    accounts = SqliteDesktopApiAccountStore(database: database);
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('replaces local playlist cache atomically with Java-compatible rows', () async {
    final playlist = File('${directory.path}/playlist.m3u')
      ..writeAsStringSync('''
#EXTM3U
#EXTINF:-1 tvg-id="news-1" tvg-chno="7" tvg-logo="https://img.test/n.png" group-title="News",News One
https://stream.test/news
#EXTINF:-1 tvg-id="sports-1" group-title="Sports",Sports One
https://stream.test/sports
#EXTINF:-1 tvg-id="news-2" group-title="News",News Two
https://stream.test/news-2
''');
    final accountId = accounts.create({
      'accountName': 'local-playlist',
      'type': 'M3U8_LOCAL',
      'm3u8Path': playlist.path,
    });
    final service = DesktopM3uCacheReloadService(database: database);

    final count = await service.reload(accountId);

    expect(count, 3);
    final categories = database.query(
      'SELECT id, categoryId, title, accountType FROM Category '
      'WHERE accountId = ? ORDER BY id',
      [accountId],
    );
    expect(categories.map((row) => row['title']), ['All', 'News', 'Sports']);
    expect(categories.map((row) => row['accountType']), everyElement('itv'));
    final allId = '${categories.first['id']}';
    final newsId = '${categories[1]['id']}';
    expect(
      database.query('SELECT COUNT(*) AS count FROM Channel WHERE categoryId = ?', [allId])
          .single['count'],
      3,
    );
    final news = database.query(
      'SELECT channelId, name, number, cmd, logo, extraJson FROM Channel '
      'WHERE categoryId = ? ORDER BY id',
      [newsId],
    );
    expect(news, hasLength(2));
    expect(news.first['channelId'], 'news-1');
    expect(news.first['name'], 'News One');
    expect(news.first['number'], '7');
    expect(news.first['cmd'], 'https://stream.test/news');
    expect(news.first['logo'], 'https://img.test/n.png');
    expect(news.first['extraJson'], contains('tvg-chno'));
  });

  test('failed or empty reload leaves the prior cache intact', () async {
    final playlist = File('${directory.path}/playlist.m3u')
      ..writeAsStringSync('''
#EXTM3U
#EXTINF:-1 group-title="News",News One
https://stream.test/news
#EXTINF:-1 group-title="Sports",Sports One
https://stream.test/sports
''');
    final accountId = accounts.create({
      'accountName': 'local-playlist',
      'type': 'M3U8_LOCAL',
      'm3u8Path': playlist.path,
    });
    final service = DesktopM3uCacheReloadService(database: database);
    await service.reload(accountId);
    final prior = database.query(
      'SELECT categoryId, title FROM Category WHERE accountId = ? ORDER BY id',
      [accountId],
    );
    playlist.writeAsStringSync('#EXTM3U\n');

    await expectLater(service.reload(accountId), throwsStateError);

    expect(
      database.query(
        'SELECT categoryId, title FROM Category WHERE accountId = ? ORDER BY id',
        [accountId],
      ),
      prior,
    );
    expect(
      database.integrityCheck(),
      'ok',
    );
  });
}
