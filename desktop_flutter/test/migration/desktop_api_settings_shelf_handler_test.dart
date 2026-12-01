import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_api_settings_shelf_handler.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_settings_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late DesktopApiSettingsShelfHandler handler;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('settings-shelf-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    handler = DesktopApiSettingsShelfHandler(
      settings: SqliteDesktopApiSettingsStore(database: database),
    );
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test('getReadsSettingsWithNoStoreCaching', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/settings')),
    );
    final body = jsonDecode(await response.readAsString()) as Map;

    expect(response.statusCode, 200);
    expect(response.headers['cache-control'], 'no-store');
    expect(body['serverPort'], '8888');
    expect(body['themeMode'], 'system');
  });

  test('putPersistsValidatedSettingsAndRejectsInvalidRequests', () async {
    final response = await handler(
      Request(
        'PUT',
        Uri.parse('http://localhost/api/v1/settings'),
        body: jsonEncode({'serverPort': '9001', 'themeMode': 'dark'}),
      ),
    );
    final body = jsonDecode(await response.readAsString()) as Map;

    expect(response.statusCode, 200);
    expect(body['serverPort'], '9001');
    expect(body['themeMode'], 'dark');
    expect(body['restartRequired'], isTrue);
    expect(
      database
          .query('SELECT serverPort FROM Configuration')
          .single['serverPort'],
      '9001',
    );

    final invalid = await handler(
      Request(
        'PUT',
        Uri.parse('http://localhost/api/v1/settings'),
        body: jsonEncode({'serverPort': '70000'}),
      ),
    );
    expect(invalid.statusCode, 400);
    expect(
      database
          .query('SELECT serverPort FROM Configuration')
          .single['serverPort'],
      '9001',
    );
  });

  test('rejectsWrongMethodsAndBoundsBodies', () async {
    final method = await handler(
      Request('DELETE', Uri.parse('http://localhost/api/v1/settings')),
    );
    expect(method.statusCode, 405);
    expect(method.headers['allow'], 'GET,PUT');

    final limited = DesktopApiSettingsShelfHandler(
      settings: SqliteDesktopApiSettingsStore(database: database),
      maxRequestBodyBytes: 2,
    );
    final tooLarge = await limited(
      Request(
        'PUT',
        Uri.parse('http://localhost/api/v1/settings'),
        body: '{"wideView":true}',
      ),
    );
    expect(tooLarge.statusCode, 413);
  });
}
