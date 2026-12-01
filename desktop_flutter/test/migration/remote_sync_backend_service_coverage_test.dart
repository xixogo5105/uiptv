import 'dart:io';

import 'package:desktop_flutter/backend/remote_sync_backend_service_coverage_contract.dart';
import 'package:test/test.dart';

void main() {
  const session = RemoteSyncSessionServiceCoverageContract();
  const client = RemoteSyncClientServiceCoverageContract();
  const secureTemp = SecureTempFileCoverageContract();

  group('RemoteSyncSessionServiceTest', () {
    test('createSession_boundsPendingApprovalsPerPeer', () {
      expect(session.boundsPendingApprovalsPerPeer(), {
        'fivePendingAccepted': true,
        'sixthRejected': true,
      });
    });
    test('sessionCapabilityMustMatchTheGeneratedTransferSecret', () {
      expect(session.transferSecretCapability(), {
        'correctSecretAccepted': true,
        'wrongSecretRejected': true,
        'nullSecretRejected': true,
        'missingSessionRejected': true,
      });
    });
    test('uploadIsClaimedOnceBeforeReadingRequestBody', () async {
      expect(await session.claimsUploadBeforeReadingBody(), {
        'bodyReadBlockedUntilRelease': true,
        'firstStatusWhileReading': 'UPLOADING',
        'secondUploadRejected': true,
        'invalidTransferFailureCaptured': true,
        'finalStatus': 'FAILED',
      });
    });
    test('boundedTransferCopy_rejectsPayloadAfterConfiguredLimit', () async {
      expect(await session.boundedTransferCopy(), {
        'throwsTooLarge': true,
        'destinationSizeAtMostLimit': true,
      });
    });
    test(
      'exportSession_acceptUpload_syncsSnapshotIntoRemoteDatabase',
      () async {
        expect(await session.exportUploadSynchronizesSnapshot(), {
          'createdStatus': 'APPROVED',
          'approvedStatus': 'APPROVED',
          'reportExists': true,
          'configurationRequested': true,
          'sourceAccountImported': true,
          'remoteTheme': 'DARK',
          'localPlayerPathPreserved': 'keep-local-player',
          'finalStatus': 'COMPLETED',
          'completedNotifierSent': true,
        });
      },
    );
    test('exportSession_archiveTransferHonorsConfigurationExclusion', () async {
      expect(await session.exportHonorsConfigurationExclusion(), {
        'reportExists': true,
        'configurationNotRequested': true,
        'sourceAccountImported': true,
        'remoteThemeNotDark': true,
        'localPlayerPathPreserved': 'keep-local-player',
        'finalStatus': 'COMPLETED',
        'completedNotifierSent': true,
      });
    });
    test('exportSession_acceptUploadStoresGenericFailureMessage', () async {
      expect(await session.exportFailureMessage(), {
        'throws': true,
        'finalStatus': 'FAILED',
        'storedMessage': 'Remote database sync failed.',
        'rawFailureNotExposed': true,
        'failedNotifierSent': true,
      });
    });
    test(
      'exportSession_acceptUploadMarksSessionFailedWhenUploadCopyFails',
      () async {
        expect(await session.exportUploadCopyFailure(), {
          'streamError': 'upload stream closed',
          'finalStatus': 'FAILED',
          'storedMessage': 'Remote database sync failed.',
          'failedNotifierSent': true,
        });
      },
    );
    test(
      'importSession_preparesDownloadSnapshot_andCompletionCleansUp',
      () async {
        expect(await session.importSnapshotPreparationAndCleanup(), {
          'statusReadyForDownload': 'READY_FOR_DOWNLOAD',
          'encryptedDownloadExists': true,
          'remoteAccountImported': true,
          'remoteTheme': 'DARK',
          'remotePlayerPath': 'copy-me',
          'finalStatus': 'COMPLETED',
          'encryptedDownloadRemoved': true,
          'completedNotifierSent': true,
        });
      },
    );
    test(
      'importApproval_reportsApprovedWhilePreparingDownloadSnapshot',
      () async {
        expect(await session.approvedWhileSnapshotPreparing(), {
          'preparationStarted': true,
          'preparingStatus': 'APPROVED',
          'preparingMessage': 'Approved. Preparing snapshot.',
          'readyStatus': 'READY_FOR_DOWNLOAD',
          'readyMessage': 'Approved. Snapshot ready.',
          'downloadExists': true,
          'downloadRemovedOnCleanup': true,
        });
      },
    );
    test('createSession_rejectsInvalidCode_andExpiresPendingRequest', () {
      expect(session.rejectsInvalidVerificationCodeAndExpires(), {
        'invalidCodeRejected': true,
        'invalidCodeMessageMentions128Bit': true,
        'statusAfter121Seconds': 'EXPIRED',
      });
    });
    test('guestHeartbeatRenewsReadyImportLeaseDuringLongApply', () {
      expect(session.heartbeatRenewsImportLease(), {
        'initialStatus': 'READY_FOR_DOWNLOAD',
        'statusAfterFirstNineMinutes': 'READY_FOR_DOWNLOAD',
        'finalStatusAfterSecondNineMinutes': 'COMPLETED',
      });
    });
  });

  group('RemoteSyncClientServiceTest', () {
    test('exportToRemote_waitsForApproval_uploadsSnapshot', () async {
      expect(await client.exportsAfterApproval(), {
        'reportExists': true,
        'healthChecked': true,
        'uploadedSessionId': 'session-1',
        'snapshotExists': true,
        'snapshotContainsLocalAccount': true,
        'uploadProgressReported': true,
      });
    });
    test(
      'exportToRemote_usesLegacyRawTransferWhenRemoteDoesNotEchoArchiveSupport',
      () async {
        expect(await client.exportsLegacyRawSnapshot(), {
          'first15AsciiBytes': 'SQLite format 3',
        });
      },
    );
    test(
      'exportToRemote_reportsRemoteFailureMessageWhenUploadPipeBreaks',
      () async {
        expect(await client.reportsUploadPipeFailure(), {
          'throws': true,
          'message': 'Remote database sync failed.',
          'causeMessage': 'Broken pipe',
        });
      },
    );
    test(
      'importFromRemote_downloadsSnapshot_syncsLocally_andCompletesRemote',
      () async {
        expect(await client.importsAndCompletesRemoteSession(), {
          'reportExists': true,
          'remoteAccountImported': true,
          'theme': 'DARK',
          'playerPath': 'remote-player',
          'completedSessionId': 'session-2',
          'completedSuccess': true,
        });
      },
    );
    test('importFromRemote_archiveTransferHonorsConfigurationAndPlayerPathExclusions', () async {
      expect(await client.importHonorsConfigurationAndPlayerExclusions(), {
        'reportExists': true,
        'configurationNotRequested': true,
        'remoteAccountImported': true,
        'themeNotDark': true,
        'localPlayerPathPreserved': 'local-player',
        'completedSessionId': 'session-config-excluded',
        'completedSuccess': true,
      });
    });
    test(
      'importFromRemote_reportsGenericFailureToRemoteWhenLocalSyncFails',
      () async {
        expect(await client.reportsLocalImportFailureToRemote(), {
          'throws': true,
          'completedSessionId': 'session-3',
          'completedSuccess': false,
          'completedMessage': 'Remote database sync failed.',
          'rawFailureNotExposed': true,
        });
      },
    );
    test('buildBaseUrl_preservesHttpScheme', () {
      expect(client.baseUrlVariants(), [
        'http://10.0.0.5:8888',
        'https://10.0.0.5:8888',
        'http://10.0.0.5:8888',
        'http://10.0.0.5:8888',
      ]);
    });
  });

  group('SecureTempFileSupportTest', () {
    test('aclRestrictionsMustBeSupportedAppliedAndVerified', () {
      expect(secureTemp.ownerOnlyAclBehavior(), {
        'oneAclEntry': true,
        'ownerPrincipal': true,
        'allowEntry': true,
        'directoryInheritFlag': true,
        'emptyAclRejected': true,
        'setAclIoFailureRejected': true,
        'missingAclViewRejected': true,
      });
    });
    test('createTempFile_usesApplicationTempDirectory', () {
      expect(secureTemp.createsSecureApplicationTempFile(), {
        'regularFile': true,
        'prefix': 'sync-',
        'suffix': '.tmp',
        'insideApplicationTempDirectory': true,
      });
    });
    test('createTempDirectory_usesApplicationTempDirectory', () {
      expect(secureTemp.createsSecureApplicationTempDirectory(), {
        'directory': true,
        'prefix': 'restore-',
        'insideApplicationTempDirectory': true,
      });
    });
    test(
      'existingApplicationDirectoryIsRestrictedAgain',
      () {
        expect(secureTemp.restrictsExistingDirectory(), {
          'modeAfterRestriction': 'rwx------',
        });
      },
      skip: Platform.isWindows
          ? 'POSIX permission bits are unavailable on Windows'
          : false,
    );
    test('ownerOnlyAccessHelpersAcceptRealDirectoryAndFile', () {
      expect(secureTemp.securesRealDirectoryAndFile(), {
        'directoryExists': true,
        'fileExists': true,
      });
    });
    test('bestEffortHelpersRejectWrongPathTypes', () {
      expect(secureTemp.rejectsWrongPathTypes(), {
        'directoryRejectedAsFile': true,
        'fileRejectedAsDirectory': true,
      });
    });
  });
}
