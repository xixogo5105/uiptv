import 'dart:io';

import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late String databasePath;
  late SqliteDatabase database;
  late SqliteDesktopApiAccountStore store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('desktop-account-store-');
    databasePath = '${directory.path}/uiptv.db';
    database = SqliteDatabase.open(databasePath);
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    store = SqliteDesktopApiAccountStore(database: database);
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('accountDetailsPersistAndExcludeProviderSecretsFromSummaries', () {
    final id = store.create(const {
      'accountName': 'stalker-main',
      'type': 'STALKER_PORTAL',
      'username': 'user',
      'password': 'sensitive-password',
      'url': 'https://provider.test/portal',
      'macAddress': '00:11:22:33:44:55',
      'pinToTop': true,
      'webPlaybackProxy': true,
    });

    final details = store.details(id)!;
    expect(details['dbId'], id);
    expect(details['password'], 'sensitive-password');
    expect(details['url'], 'https://provider.test/portal/');
    expect(details['macAddress'], '00:11:22:33:44:55');
    expect(details['pinToTop'], isTrue);
    expect(details['cacheEnabled'], isTrue);
    expect(details['parentalLock'], isTrue);
    expect(details['httpMethod'], 'GET');
    expect(details['timezone'], 'Europe/London');

    database.execute(
      'INSERT INTO Category(id, categoryId, accountId, accountType, title) '
      'VALUES (11, ?, ?, ?, ?)',
      ['provider-category', id, 'STALKER_PORTAL', 'Live'],
    );
    database.execute(
      'INSERT INTO Channel(id, channelId, categoryId, name) VALUES (21, ?, ?, ?)',
      ['provider-channel', '11', 'News'],
    );
    database.execute(
      'INSERT INTO AccountInfo(accountId, expireDate, accountStatus) '
      'VALUES (?, ?, ?)',
      [id, '2000-01-01 00:00:00', 'SUSPENDED'],
    );

    final summary = store.summaries().single;
    expect(summary['dbId'], id);
    expect(summary['pinToTop'], isTrue);
    expect(summary['typeDisplay'], 'Stalker Portal');
    expect(summary['categoryCount'], 1);
    expect(summary['channelCount'], 1);
    expect(summary['expiryDate'], '1 Jan 00');
    expect(summary['expiryState'], 'expired');
    expect(summary['accountStatus'], 'suspended');
    expect(summary['categoryCountDisplay'], '1');
    expect(summary.containsKey('password'), isFalse);
  });

  test('updatesAndDeletesByDatabaseIdAndSurvivesDatabaseReopen', () {
    final id = store.create(const {
      'accountName': 'editable',
      'type': 'M3U8_URL',
      'm3u8Path': 'https://playlist.test/list.m3u',
      'cacheEnabled': true,
    });
    final updated = store.update(id, const {
      'accountName': 'renamed',
      'type': 'M3U8_URL',
      'cacheEnabled': false,
      'pinToTop': true,
    })!;
    expect(updated['dbId'], id);
    expect(updated['accountName'], 'renamed');
    expect(updated['m3u8Path'], 'https://playlist.test/list.m3u');
    expect(updated['cacheEnabled'], isFalse);
    expect(updated['pinToTop'], isTrue);

    database.close();
    database = SqliteDatabase.open(databasePath);
    store = SqliteDesktopApiAccountStore(database: database);
    expect(store.details(id)!['accountName'], 'renamed');
    expect(store.delete(id), isTrue);
    expect(store.details(id), isNull);
    expect(store.delete(id), isFalse);
  });

  test('createWithExistingNameMatchesJavaAccountSaveUpsertBehavior', () {
    final originalId = store.create(const {
      'accountName': 'same-name',
      'type': 'M3U8_URL',
      'username': 'first',
      'm3u8Path': 'https://playlist.test/first.m3u',
    });
    final secondId = store.create(const {
      'accountName': 'same-name',
      'type': 'M3U8_URL',
      'username': 'second',
      'm3u8Path': 'https://playlist.test/second.m3u',
    });

    expect(secondId, originalId);
    expect(store.summaries(), hasLength(1));
    expect(store.details(originalId)!['username'], 'second');
  });

  test('editingOtherFieldsPreservesXtremeCredentialSelection', () {
    final id = store.create({
      'accountName': 'xtreme',
      'type': 'XTREME_API',
      'xtremeCredentials': const [
        {'username': 'primary', 'password': 'primary-secret', 'default': true},
        {'username': 'secondary', 'password': 'secondary-secret'},
      ],
    });

    final updated = store.update(id, const {
      'accountName': 'xtreme-renamed',
      'type': 'XTREME_API',
    })!;
    expect(updated['username'], 'primary');
    expect(updated['password'], 'primary-secret');
    expect(updated['xtremeCredentials'], [
      {'username': 'primary', 'password': 'primary-secret', 'default': true},
      {
        'username': 'secondary',
        'password': 'secondary-secret',
        'default': false,
      },
    ]);
  });

  test('rejectsUnknownFieldsWrongTypesAndUnsupportedAccountTypes', () {
    expect(
      () => store.create(const {
        'accountName': 'invalid',
        'type': 'M3U8_URL',
        'providerToken': 'must-not-persist',
      }),
      throwsArgumentError,
    );
    expect(
      () => store.create(const {
        'accountName': 'invalid',
        'type': 'M3U8_URL',
        'cacheEnabled': 'true',
      }),
      throwsArgumentError,
    );
    expect(
      () =>
          store.create(const {'accountName': 'invalid', 'type': 'UNSUPPORTED'}),
      throwsArgumentError,
    );
  });
}
