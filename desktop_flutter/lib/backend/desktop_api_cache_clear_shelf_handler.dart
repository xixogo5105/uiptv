import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'sqlite_database.dart';

/// Performs the Java `/api/v1/cache` and `/api/v1/watching-now/history`
/// mutations transactionally against the migrated SQLite database.
class DesktopApiCacheClearShelfHandler {
  const DesktopApiCacheClearShelfHandler({required this.database});

  final SqliteDatabase database;

  Response call(Request request) {
    if (request.method.toUpperCase() != 'DELETE') {
      return Response(
        HttpStatus.methodNotAllowed,
        body: jsonEncode({'error': 'Method not allowed'}),
        headers: const {
          'Allow': 'DELETE',
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
        },
      );
    }
    final path = request.requestedUri.path;
    if (path == '/api/v1/watching-now/history') {
      database.transaction(() {
        database.execute('DELETE FROM SeriesWatchState');
        database.execute('DELETE FROM SeriesWatchingNowSnapshot');
        database.execute('DELETE FROM VodWatchState');
      });
      return _ok();
    }
    if (path != '/api/v1/cache') {
      return _error(HttpStatus.notFound, 'Not found');
    }

    final accountId = request.requestedUri.queryParameters['accountId'];
    if (accountId != null &&
        database.query('SELECT id FROM Account WHERE id = ? LIMIT 1', [
          accountId,
        ]).isEmpty) {
      return _error(HttpStatus.notFound, 'Account not found');
    }

    database.transaction(() {
      if (accountId == null) {
        for (final table in _cacheTables) {
          database.execute('DELETE FROM $table');
        }
        database.execute("UPDATE Account SET serverPortalUrl = ''");
        return;
      }
      database.execute(
        'DELETE FROM Channel WHERE categoryId IN '
        '(SELECT id FROM Category WHERE accountId = ?)',
        [accountId],
      );
      for (final table in const [
        'Category',
        'VodCategory',
        'VodChannel',
        'SeriesCategory',
        'SeriesChannel',
        'SeriesEpisode',
      ]) {
        database.execute('DELETE FROM $table WHERE accountId = ?', [accountId]);
      }
      database.execute("UPDATE Account SET serverPortalUrl = '' WHERE id = ?", [
        accountId,
      ]);
    });
    return _ok();
  }

  static const _cacheTables = [
    'Category',
    'Channel',
    'VodCategory',
    'VodChannel',
    'SeriesCategory',
    'SeriesChannel',
    'SeriesEpisode',
  ];

  Response _ok() => Response.ok(
    jsonEncode({'status': 'ok'}),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );

  Response _error(int status, String message) => Response(
    status,
    body: jsonEncode({'error': message}),
    headers: const {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  );
}
