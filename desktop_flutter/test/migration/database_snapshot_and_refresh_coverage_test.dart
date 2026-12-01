import 'package:desktop_flutter/backend/database_snapshot_concurrency_contract.dart';
import 'package:test/test.dart';

void main() {
  const snapshots = DatabaseSnapshotConcurrencyContract();
  const logos = LogoResolverReloadContract();
  const refresh = AppDataRefreshContract();
  const bookmarks = BookmarkServiceListenersContract();

  group('DatabaseSnapshotConcurrencyTest', () {
    test('incompatibleWalPageSizeFailsWithoutReplacingTheTarget', () {
      expect(snapshots.rejectsIncompatibleWalPageSize(), {
        'restoreThrowsSqlException': true, 'targetValue': 'original', 'integrityCheckPasses': true,
      });
    });
    test('activeWalReaderKeepsItsSnapshotUntilCommit', () {
      expect(snapshots.preservesActiveWalReaderSnapshotUntilCommit(), {
        'beforeRestore': 'original', 'duringReaderSnapshot': 'original',
        'afterReaderCommit': 'source', 'secondCommitAccepted': true,
      });
    });
    test('existingConnectionsSeeRestoredDataAndCanStillWrite', () {
      expect(snapshots.restoredConnectionsRemainWritable(['WAL', 'DELETE']), {
        'modes': ['WAL', 'DELETE'],
        'restoredValues': ['source', 'source'],
        'reopenedValues': ['committed-after-restore', 'committed-after-restore'],
        'integrityChecksPass': true,
      });
    });
    test('activeWriterRejectsRestoreWithoutLosingCommittedData', () {
      expect(snapshots.rejectsRestoreDuringActiveWriter(), {
        'restoreThrowsSqlException': true, 'reopenedValueAfterWriterCommit': 'writer',
        'integrityCheckPasses': true,
      });
    });
    test('invalidSnapshotLeavesOriginalUsable', () {
      expect(snapshots.rejectsInvalidSnapshotAndPreservesTarget(), {
        'restoreThrowsSqlException': true, 'targetValue': 'original',
      });
    });
  });

  group('LogoResolverReloadTest', () {
    test('catalogueRefreshNeverStartsArtworkNetworkRequests', () {
      expect(logos.catalogueRefreshDoesNotRequestArtwork(1000), {
        'resolvedLogos': List<String>.filled(1000, ''), 'httpInteractions': 0,
      });
    });
    test('failedArtworkCatalogIsNotRetriedForEveryChannel', () {
      expect(logos.failedArtworkCatalogueIsRequestedOnce(1000, 503), {
        'catalogueLoadAttempts': 1000, 'httpRequests': 1,
      });
    });
  });

  test('AppDataRefreshServiceTest.refreshAfterDatabaseChange_notifiesAccountBookmarkAndConfigurationListeners', () {
    expect(refresh.refreshListenersAfterDatabaseChange(), {
      'accountNotifications': 1, 'configurationNotifications': 1,
      'bookmarkRevisionIncreased': true,
    });
  });

  test('BookmarkServiceCoverageTest.listenersAndTimestamps_updateOnMutations_andIgnoreFailingListeners', () {
    expect(bookmarks.saveAndRemoveWithListenerFailures(), {
      'revisionIncreasedAfterSave': true, 'listenerSawCurrentRevision': true,
      'timestampNotEarlierThanBeforeSave': true, 'listenerSawCurrentTimestamp': true,
      'revisionIncreasedAfterRemove': true, 'failingListenerIgnored': true,
    });
  });
}
