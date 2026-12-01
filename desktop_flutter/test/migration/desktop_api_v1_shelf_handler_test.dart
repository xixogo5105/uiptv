import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_api_v1_shelf_handler.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_settings_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late DesktopApiV1ShelfHandler handler;
  var fallbackCalls = 0;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('desktop-api-v1-shelf-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    fallbackCalls = 0;
    handler = DesktopApiV1ShelfHandler(
      accounts: SqliteDesktopApiAccountStore(database: database),
      settings: SqliteDesktopApiSettingsStore(database: database),
      fallback: (_) {
        fallbackCalls++;
        return Response(501, body: 'not migrated');
      },
    );
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('routesAccountCrudAndSettingsToPersistentServices', () async {
    final created = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/accounts'),
        body: jsonEncode({
          'accountName': 'shelf-local',
          'type': 'M3U8_URL',
          'm3u8Path': 'https://playlist.test/list.m3u',
        }),
      ),
    );
    expect(created.statusCode, 201);

    final settings = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/settings')),
    );
    expect(settings.statusCode, 200);
    expect(fallbackCalls, 0);
  });

  test('delegatesNotYetMigratedOperationsWithoutFabricatingResults', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/bookmarks')),
    );
    expect(response.statusCode, 501);
    expect(await response.readAsString(), 'not migrated');
    expect(fallbackCalls, 1);
  });
}
