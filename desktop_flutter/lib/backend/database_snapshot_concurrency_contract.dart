import 'dart:io';

import 'artwork_catalog_refresh.dart';
import 'change_notifications.dart';
import 'sqlite_database.dart';
import 'sqlite_database_snapshot.dart';

class DatabaseSnapshotConcurrencyContract {
  const DatabaseSnapshotConcurrencyContract();

  Map<String, Object?> rejectsIncompatibleWalPageSize() {
    final directory = Directory.systemTemp.createTempSync('uiptv-wal-pages-');
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final source = SqliteDatabase.open(sourcePath);
    final target = SqliteDatabase.open(targetPath);
    try {
      source.executeScript('PRAGMA page_size=8192');
      _createSample(source, 'source');
      target.executeScript('PRAGMA page_size=4096');
      target.executeScript('PRAGMA journal_mode=WAL');
      _createSample(target, 'original');
      var restoreThrowsSqlException = false;
      try {
        SqliteDatabaseSnapshot.restore(sourcePath, targetPath);
      } on SqliteDatabaseException {
        restoreThrowsSqlException = true;
      }
      return {
        'restoreThrowsSqlException': restoreThrowsSqlException,
        'targetValue': _sampleValue(target),
        'integrityCheckPasses': target.integrityCheck() == 'ok',
      };
    } finally {
      source.close();
      target.close();
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> preservesActiveWalReaderSnapshotUntilCommit() {
    final directory = Directory.systemTemp.createTempSync('uiptv-wal-reader-');
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final source = SqliteDatabase.open(sourcePath);
    final reader = SqliteDatabase.open(targetPath);
    try {
      _createSample(source, 'source');
      reader.executeScript('PRAGMA journal_mode=WAL');
      _createSample(reader, 'original');
      reader.executeScript('BEGIN');
      final beforeRestore = _sampleValue(reader);
      SqliteDatabaseSnapshot.restore(sourcePath, targetPath);
      final duringReaderSnapshot = _sampleValue(reader);
      reader.executeScript('COMMIT');
      final afterReaderCommit = _sampleValue(reader);
      reader.executeScript('BEGIN');
      reader.executeScript('COMMIT');
      return {
        'beforeRestore': beforeRestore,
        'duringReaderSnapshot': duringReaderSnapshot,
        'afterReaderCommit': afterReaderCommit,
        'secondCommitAccepted': true,
      };
    } finally {
      source.close();
      reader.close();
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> restoredConnectionsRemainWritable(
    List<String> journalModes,
  ) {
    final restoredValues = <String>[];
    final reopenedValues = <String>[];
    final integrityChecksPass = <bool>[];
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-restore-writes-',
    );
    try {
      for (var index = 0; index < journalModes.length; index++) {
        final mode = journalModes[index];
        final sourcePath = '${directory.path}/source-$index.db';
        final targetPath = '${directory.path}/target-$index.db';
        final source = SqliteDatabase.open(sourcePath);
        final live = SqliteDatabase.open(targetPath);
        try {
          _createSample(source, 'source');
          live.executeScript('PRAGMA journal_mode=$mode');
          _createSample(live, 'original');
          SqliteDatabaseSnapshot.restore(sourcePath, targetPath);
          restoredValues.add(_sampleValue(live));
          live.execute("UPDATE sample SET value='committed-after-restore'");
          final reopened = SqliteDatabase.open(targetPath);
          try {
            reopenedValues.add(_sampleValue(reopened));
          } finally {
            reopened.close();
          }
          integrityChecksPass.add(live.integrityCheck() == 'ok');
        } finally {
          source.close();
          live.close();
        }
      }
      return {
        'modes': journalModes,
        'restoredValues': restoredValues,
        'reopenedValues': reopenedValues,
        'integrityChecksPass': integrityChecksPass.every((value) => value),
      };
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> rejectsRestoreDuringActiveWriter() {
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-active-writer-',
    );
    final sourcePath = '${directory.path}/source.db';
    final targetPath = '${directory.path}/target.db';
    final source = SqliteDatabase.open(sourcePath);
    final live = SqliteDatabase.open(targetPath);
    try {
      _createSample(source, 'source');
      live.executeScript('PRAGMA journal_mode=WAL');
      _createSample(live, 'original');
      live.executeScript('BEGIN');
      live.execute("UPDATE sample SET value='writer'");
      var restoreThrowsSqlException = false;
      try {
        SqliteDatabaseSnapshot.restore(sourcePath, targetPath);
      } on SqliteDatabaseException {
        restoreThrowsSqlException = true;
      }
      live.executeScript('COMMIT');
      final reopened = SqliteDatabase.open(targetPath);
      try {
        return {
          'restoreThrowsSqlException': restoreThrowsSqlException,
          'reopenedValueAfterWriterCommit': _sampleValue(reopened),
          'integrityCheckPasses': reopened.integrityCheck() == 'ok',
        };
      } finally {
        reopened.close();
      }
    } finally {
      source.close();
      live.close();
      directory.deleteSync(recursive: true);
    }
  }

  Map<String, Object?> rejectsInvalidSnapshotAndPreservesTarget() {
    final directory = Directory.systemTemp.createTempSync(
      'uiptv-invalid-snapshot-',
    );
    final sourcePath = '${directory.path}/invalid.db';
    final targetPath = '${directory.path}/target.db';
    File(sourcePath).writeAsStringSync('invalid snapshot');
    final live = SqliteDatabase.open(targetPath);
    try {
      _createSample(live, 'original');
      var restoreThrowsSqlException = false;
      try {
        SqliteDatabaseSnapshot.restore(sourcePath, targetPath);
      } on SqliteDatabaseException {
        restoreThrowsSqlException = true;
      }
      return {
        'restoreThrowsSqlException': restoreThrowsSqlException,
        'targetValue': _sampleValue(live),
      };
    } finally {
      live.close();
      directory.deleteSync(recursive: true);
    }
  }

  void _createSample(SqliteDatabase database, String value) {
    database.executeScript('CREATE TABLE sample(value TEXT)');
    database.execute('INSERT INTO sample(value) VALUES (?)', [value]);
  }

  String _sampleValue(SqliteDatabase database) =>
      database.query('SELECT value FROM sample').single['value'] as String;
}

class LogoResolverReloadContract {
  const LogoResolverReloadContract();

  Map<String, Object?> catalogueRefreshDoesNotRequestArtwork(int channelCount) {
    final gate = ArtworkCatalogRefreshGate();
    var httpInteractions = 0;
    final resolvedLogos = [
      for (var index = 0; index < channelCount; index++)
        gate.resolve(
          providerLogo: '',
          catalogueReloadActive: true,
          resolveFromCatalogue: () {
            httpInteractions++;
            return 'https://example.invalid/logo-$index.png';
          },
        ),
    ];
    return {
      'resolvedLogos': resolvedLogos,
      'httpInteractions': httpInteractions,
    };
  }

  Map<String, Object?> failedArtworkCatalogueIsRequestedOnce(
    int channelCount,
    int responseStatus,
  ) {
    final gate = ArtworkCatalogRefreshGate();
    var httpRequests = 0;
    var now = 1000;
    for (var index = 0; index < channelCount; index++) {
      gate.ensureLoaded(
        nowMs: now,
        fetch: () {
          httpRequests++;
          return responseStatus;
        },
      );
      now++;
    }
    return {
      'catalogueLoadAttempts': channelCount,
      'httpRequests': httpRequests,
    };
  }
}

class AppDataRefreshContract {
  const AppDataRefreshContract();

  Map<String, Object?> refreshListenersAfterDatabaseChange() {
    var accountNotifications = 0;
    var configurationNotifications = 0;
    final bookmarks = BookmarkChangeNotifier(clock: () => 123456);
    final revisionBefore = bookmarks.revision;
    const AppDataRefreshService().refreshAfterDatabaseChange(
      refreshAccounts: () => accountNotifications++,
      bookmarks: bookmarks,
      notifyConfiguration: () => configurationNotifications++,
    );
    return {
      'accountNotifications': accountNotifications,
      'configurationNotifications': configurationNotifications,
      'bookmarkRevisionIncreased': bookmarks.revision > revisionBefore,
    };
  }
}

class BookmarkServiceListenersContract {
  const BookmarkServiceListenersContract();

  Map<String, Object?> saveAndRemoveWithListenerFailures() {
    var now = 1000;
    final service = BookmarkChangeNotifier(clock: () => now);
    final beforeTimestamp = service.lastUpdatedAtMs;
    final beforeRevision = service.revision;
    var observedRevision = 0;
    var observedTimestamp = 0;
    service.addListener((revision, timestamp) {
      observedRevision = revision;
      observedTimestamp = timestamp;
    });
    service.addListener((_, __) => throw StateError('boom'));
    service.addListener(null);

    service.notifyChanged();
    final revisionAfterSave = service.revision;
    final timestampAfterSave = service.lastUpdatedAtMs;
    final listenerSawCurrentRevision = observedRevision == revisionAfterSave;
    final listenerSawCurrentTimestamp = observedTimestamp == timestampAfterSave;
    now++;
    service.notifyChanged();

    return {
      'revisionIncreasedAfterSave': revisionAfterSave > beforeRevision,
      'listenerSawCurrentRevision': listenerSawCurrentRevision,
      'timestampNotEarlierThanBeforeSave':
          timestampAfterSave >= beforeTimestamp,
      'listenerSawCurrentTimestamp': listenerSawCurrentTimestamp,
      'revisionIncreasedAfterRemove': service.revision > revisionAfterSave,
      'failingListenerIgnored': service.revision > revisionAfterSave,
    };
  }
}
