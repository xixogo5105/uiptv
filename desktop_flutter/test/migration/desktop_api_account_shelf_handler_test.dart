import 'dart:convert';
import 'dart:io';

import 'package:desktop_flutter/backend/desktop_api_account_shelf_handler.dart';
import 'package:desktop_flutter/backend/sqlite_database.dart';
import 'package:desktop_flutter/backend/sqlite_desktop_api_account_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SqliteDatabase database;
  late DesktopApiAccountShelfHandler handler;
  var fallbackCalls = 0;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('account-api-handler-');
    database = SqliteDatabase.open('${directory.path}/uiptv.db');
    database.executeScript(
      File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
    );
    fallbackCalls = 0;
    handler = DesktopApiAccountShelfHandler(
      accounts: SqliteDesktopApiAccountStore(database: database),
      fallback: (_) {
        fallbackCalls++;
        return Response.notFound('unhandled');
      },
    );
  });

  tearDown(() {
    database.close();
    directory.deleteSync(recursive: true);
  });

  test(
    'accountCollectionCreatesListsAndReturnsPrivateDetailsByDatabaseId',
    () async {
      final created = await handler.call(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/accounts'),
          body: jsonEncode({
            'accountName': 'account-one',
            'type': 'M3U8_URL',
            'username': 'provider-user',
            'password': 'provider-password',
            'm3u8Path': 'https://provider.test/list.m3u',
          }),
        ),
      );
      final detail = jsonDecode(await created.readAsString()) as Map;
      expect(created.statusCode, 201);
      expect(detail['dbId'], isNotEmpty);
      expect(detail['password'], 'provider-password');

      final list = await handler.call(
        Request('GET', Uri.parse('http://localhost/api/v1/accounts')),
      );
      final summaries = jsonDecode(await list.readAsString()) as List;
      expect(list.statusCode, 200);
      expect(summaries, hasLength(1));
      expect((summaries.single as Map).containsKey('password'), isFalse);

      final reloaded = await handler.call(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/accounts/${detail['dbId']}'),
        ),
      );
      expect(reloaded.statusCode, 200);
      expect(
        (jsonDecode(await reloaded.readAsString()) as Map)['password'],
        'provider-password',
      );
      expect(fallbackCalls, 0);
    },
  );

  test('accountResourceUpdatesAndDeletesByDatabaseId', () async {
    final id = SqliteDesktopApiAccountStore(database: database).create(const {
      'accountName': 'before',
      'type': 'M3U8_URL',
      'm3u8Path': 'https://provider.test/list.m3u',
    });
    final updated = await handler.call(
      Request(
        'PUT',
        Uri.parse('http://localhost/api/v1/accounts/$id'),
        body: jsonEncode({'accountName': 'after', 'type': 'M3U8_URL'}),
      ),
    );
    expect(updated.statusCode, 200);
    expect(
      (jsonDecode(await updated.readAsString()) as Map)['accountName'],
      'after',
    );

    final deleted = await handler.call(
      Request('DELETE', Uri.parse('http://localhost/api/v1/accounts/$id')),
    );
    expect(deleted.statusCode, 200);
    expect(jsonDecode(await deleted.readAsString()), {'status': 'deleted'});
    final missing = await handler.call(
      Request('GET', Uri.parse('http://localhost/api/v1/accounts/$id')),
    );
    expect(missing.statusCode, 404);
  });

  test('validatesMethodsBodiesAndAccountIds', () async {
    final wrongMethod = await handler.call(
      Request('PATCH', Uri.parse('http://localhost/api/v1/accounts')),
    );
    expect(wrongMethod.statusCode, 405);
    expect(wrongMethod.headers['allow'], 'GET,POST');

    final malformed = await handler.call(
      Request('POST', Uri.parse('http://localhost/api/v1/accounts'), body: '{'),
    );
    expect(malformed.statusCode, 400);

    final invalidId = await handler.call(
      Request('GET', Uri.parse('http://localhost/api/v1/accounts/not-an-id')),
    );
    expect(invalidId.statusCode, 404);
  });

  test('boundsAccountBodiesAndDelegatesOtherAccountRoutes', () async {
    final bounded = DesktopApiAccountShelfHandler(
      accounts: SqliteDesktopApiAccountStore(database: database),
      fallback: (_) => Response.notFound('unhandled'),
      maxRequestBodyBytes: 4,
    );
    final tooLarge = await bounded.call(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/accounts'),
        body: '12345',
      ),
    );
    expect(tooLarge.statusCode, 413);

    final delegated = await handler.call(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/accounts/import'),
        body: '{}',
      ),
    );
    expect(delegated.statusCode, 404);
    expect(fallbackCalls, 1);
  });
}
