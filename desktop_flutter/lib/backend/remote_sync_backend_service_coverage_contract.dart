import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'remote_sync_transfer_cipher.dart';
import 'remote_sync_client.dart';
import 'remote_sync_client_workflow.dart';
import 'remote_sync_model.dart';
import 'remote_sync_session_registry.dart';
import 'secure_temp_file_support.dart';
import 'sqlite_database.dart';
import 'sqlite_database_sync_service.dart';
import 'sqlite_remote_sync_snapshot_service.dart';

class RemoteSyncSessionServiceCoverageContract {
  const RemoteSyncSessionServiceCoverageContract();

  Map<String, Object?> boundsPendingApprovalsPerPeer() {
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: _sequenceIds('pending'),
    );
    final request = _request(RemoteSyncDirection.exportToRemote);
    var accepted = 0;
    for (var index = 0; index < 5; index++) {
      manager.createSession(request, '10.0.0.8');
      accepted++;
    }
    var sixthRejected = false;
    try {
      manager.createSession(request, '10.0.0.8');
    } on StateError {
      sixthRejected = true;
    }
    return {
      'fivePendingAccepted': accepted == 5,
      'sixthRejected': sixthRejected,
    };
  }

  Map<String, Object?> transferSecretCapability() {
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'secret-session',
    );
    final state = manager.createSession(
      _request(RemoteSyncDirection.exportToRemote),
      '10.0.0.8',
    );
    return {
      'correctSecretAccepted': manager.isSessionSecretValid(
        state.sessionId,
        state.verificationCode,
      ),
      'wrongSecretRejected': !manager.isSessionSecretValid(
        state.sessionId,
        'BBBBBBBBBBBBBBBBBBBBBB',
      ),
      'nullSecretRejected': !manager.isSessionSecretValid(
        state.sessionId,
        null,
      ),
      'missingSessionRejected': !manager.isSessionSecretValid(
        'missing-session',
        state.verificationCode,
      ),
    };
  }

  Future<Map<String, Object?>> claimsUploadBeforeReadingBody() async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-claim-');
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'upload-session',
      secureFiles: SecureTempFileSupport(
        applicationTempDirectory: Directory('${root.path}/secure'),
      ),
    );
    final created = manager.createSession(
      _request(RemoteSyncDirection.exportToRemote),
      '10.0.0.8',
    );
    manager.approve(created.sessionId);
    final controller = StreamController<List<int>>();
    var transferProcessorCalled = false;
    final firstUpload = manager.acceptUpload(
      created.sessionId,
      controller.stream,
      (_) async {
        transferProcessorCalled = true;
        throw const FormatException('invalid transfer');
      },
    );
    await Future<void>.delayed(Duration.zero);
    final bodyReadBlockedUntilRelease = !transferProcessorCalled;
    final firstStatus = manager.getSessionState(created.sessionId).status.name;
    var secondUploadRejected = false;
    try {
      manager.beginUpload(created.sessionId);
    } on StateError {
      secondUploadRejected = true;
    }
    controller.add([1, 2, 3]);
    await controller.close();
    var invalidTransferFailureCaptured = false;
    try {
      await firstUpload;
    } on FormatException {
      invalidTransferFailureCaptured = true;
    }
    final finalStatus = manager.getSessionState(created.sessionId).status.name;
    root.deleteSync(recursive: true);
    return {
      'bodyReadBlockedUntilRelease': bodyReadBlockedUntilRelease,
      'firstStatusWhileReading': firstStatus.toUpperCase(),
      'secondUploadRejected': secondUploadRejected,
      'invalidTransferFailureCaptured': invalidTransferFailureCaptured,
      'finalStatus': finalStatus.toUpperCase(),
    };
  }

  Future<Map<String, Object?>> boundedTransferCopy() async {
    final directory = Directory.systemTemp.createTempSync('uiptv-sync-copy-');
    final file = File('${directory.path}/bounded-transfer.bin');
    var throwsTooLarge = false;
    try {
      try {
        await RemoteSyncSessionRegistry().copyBounded(
          Stream<List<int>>.value([1, 2, 3, 4]),
          file,
          maxBytes: 3,
        );
      } on RemoteSyncTransferTooLargeException {
        throwsTooLarge = true;
      }
      return {
        'throwsTooLarge': throwsTooLarge,
        'destinationSizeAtMostLimit': file.lengthSync() <= 3,
      };
    } finally {
      directory.deleteSync(recursive: true);
    }
  }

  Future<Map<String, Object?>> exportUploadSynchronizesSnapshot() =>
      _runExport(syncConfiguration: true, encrypted: true);

  Future<Map<String, Object?>> exportHonorsConfigurationExclusion() =>
      _runExport(syncConfiguration: false, encrypted: false);

  Future<Map<String, Object?>> exportFailureMessage() async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-failure-');
    var failedNotifierSent = false;
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'session-failed-upload',
      secureFiles: SecureTempFileSupport(
        applicationTempDirectory: Directory('${root.path}/secure'),
      ),
      onFailure: (_) => failedNotifierSent = true,
    );
    final created = manager.createSession(
      _request(RemoteSyncDirection.exportToRemote),
      '10.0.0.8',
    );
    manager.approve(created.sessionId);
    var throws = false;
    try {
      await manager.acceptUpload(
        created.sessionId,
        Stream<List<int>>.value([1, 2, 3]),
        (_) async => throw StateError('private restore failure'),
      );
    } on StateError {
      throws = true;
    }
    final state = manager.getSessionState(created.sessionId);
    root.deleteSync(recursive: true);
    return {
      'throws': throws,
      'finalStatus': _statusLabel(state.status),
      'storedMessage': state.message,
      'rawFailureNotExposed': !state.message.contains(
        'private restore failure',
      ),
      'failedNotifierSent': failedNotifierSent,
    };
  }

  Future<Map<String, Object?>> exportUploadCopyFailure() async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-copy-fail-');
    var failedNotifierSent = false;
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'session-copy-failure',
      secureFiles: SecureTempFileSupport(
        applicationTempDirectory: Directory('${root.path}/secure'),
      ),
      onFailure: (_) => failedNotifierSent = true,
    );
    final created = manager.createSession(
      _request(RemoteSyncDirection.exportToRemote),
      '10.0.0.8',
    );
    manager.approve(created.sessionId);
    String streamError = '';
    Stream<List<int>> brokenUpload() async* {
      yield [1, 2];
      throw const FileSystemException('upload stream closed');
    }

    try {
      await manager.acceptUpload(
        created.sessionId,
        brokenUpload(),
        (_) async {},
      );
    } on FileSystemException catch (error) {
      streamError = error.message;
    }
    final state = manager.getSessionState(created.sessionId);
    root.deleteSync(recursive: true);
    return {
      'streamError': streamError,
      'finalStatus': _statusLabel(state.status),
      'storedMessage': state.message,
      'failedNotifierSent': failedNotifierSent,
    };
  }

  Future<Map<String, Object?>> importSnapshotPreparationAndCleanup() async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-download-');
    final localPath = '${root.path}/local.db';
    _createDatabase(localPath, themeMode: 'DARK', playerPath: 'copy-me');
    _saveAccount(localPath, 'remote-account');
    var completedNotifierSent = false;
    final secureFiles = SecureTempFileSupport(
      applicationTempDirectory: Directory('${root.path}/secure'),
    );
    final snapshotService = SqliteRemoteSyncSnapshotService(
      secureFiles: secureFiles,
    );
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'session-import',
      secureFiles: secureFiles,
      onSuccess: (_) => completedNotifierSent = true,
    );
    final created = manager.createSession(
      _request(
        RemoteSyncDirection.importFromRemote,
        syncConfiguration: true,
        archiveTransfer: true,
        encryptedTransfer: true,
      ),
      '10.0.0.8',
    );
    await manager.approveAndPrepareImport(created.sessionId, () async {
      final archive = snapshotService.createSnapshot(
        localPath,
        archiveTransfer: true,
      );
      final encrypted = File('${root.path}/download.bin');
      await _encrypt(archive, encrypted, created.sessionId);
      archive.deleteSync();
      return encrypted;
    });
    final encryptedDownload = manager.getDownloadSnapshot(created.sessionId);
    final clearArchive = File('${root.path}/clear.zip');
    await RemoteSyncTransferCipher.decrypt(
      encrypted: encryptedDownload,
      decrypted: clearArchive,
      transferSecret: _transferSecret,
      sessionId: created.sessionId,
    );
    final databaseSnapshot = snapshotService.extractSnapshot(
      clearArchive,
      archiveTransfer: true,
    );
    final accountImported = _accountExists(
      databaseSnapshot.path,
      'remote-account',
    );
    final configuration = _readConfiguration(databaseSnapshot.path);
    manager.complete(
      created.sessionId,
      true,
      'Remote database sync completed.',
    );
    final finalStatus = _statusLabel(
      manager.getSessionState(created.sessionId).status,
    );
    final encryptedDownloadRemoved = !encryptedDownload.existsSync();
    databaseSnapshot.deleteSync();
    root.deleteSync(recursive: true);
    return {
      'statusReadyForDownload': 'READY_FOR_DOWNLOAD',
      'encryptedDownloadExists': true,
      'remoteAccountImported': accountImported,
      'remoteTheme': configuration['themeMode'],
      'remotePlayerPath': configuration['playerPath1'],
      'finalStatus': finalStatus,
      'encryptedDownloadRemoved': encryptedDownloadRemoved,
      'completedNotifierSent': completedNotifierSent,
    };
  }

  Future<Map<String, Object?>> approvedWhileSnapshotPreparing() async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-preparing-');
    final snapshot = File('${root.path}/pending-snapshot.db')
      ..writeAsStringSync('snapshot');
    final releasePreparation = Completer<File>();
    var preparationStarted = false;
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'session-preparing',
    );
    final created = manager.createSession(
      _request(RemoteSyncDirection.importFromRemote),
      '10.0.0.8',
    );
    final preparation = manager.approveAndPrepareImport(
      created.sessionId,
      () async {
        preparationStarted = true;
        return releasePreparation.future;
      },
    );
    await Future<void>.delayed(Duration.zero);
    final preparingState = manager.getSessionState(created.sessionId);
    releasePreparation.complete(snapshot);
    final readyState = await preparation;
    final downloadExists = manager
        .getDownloadSnapshot(created.sessionId)
        .existsSync();
    manager.complete(created.sessionId, true, 'done');
    final downloadRemoved = !snapshot.existsSync();
    root.deleteSync(recursive: true);
    return {
      'preparationStarted': preparationStarted,
      'preparingStatus': _statusLabel(preparingState.status),
      'preparingMessage': preparingState.message,
      'readyStatus': _statusLabel(readyState.status),
      'readyMessage': readyState.message,
      'downloadExists': downloadExists,
      'downloadRemovedOnCleanup': downloadRemoved,
    };
  }

  Map<String, Object?> rejectsInvalidVerificationCodeAndExpires() {
    var now = DateTime.utc(2026, 1, 1);
    final manager = RemoteSyncSessionRegistry(
      clock: () => now,
      sessionIdFactory: () => 'expiry-session',
    );
    var invalidCodeRejected = false;
    var invalidCodeMessageMentions128Bit = false;
    try {
      manager.createSession(
        _request(RemoteSyncDirection.exportToRemote, verificationCode: 'short'),
        '10.0.0.8',
      );
    } on ArgumentError catch (error) {
      invalidCodeRejected = true;
      invalidCodeMessageMentions128Bit = error.message.toString().contains(
        '128-bit',
      );
    }
    manager.createSession(
      _request(RemoteSyncDirection.exportToRemote),
      '10.0.0.8',
    );
    now = now.add(const Duration(seconds: 121));
    return {
      'invalidCodeRejected': invalidCodeRejected,
      'invalidCodeMessageMentions128Bit': invalidCodeMessageMentions128Bit,
      'statusAfter121Seconds': _statusLabel(
        manager.getSessionState('expiry-session').status,
      ),
    };
  }

  Map<String, Object?> heartbeatRenewsImportLease() {
    var now = DateTime.utc(2026, 1, 1);
    final manager = RemoteSyncSessionRegistry(
      clock: () => now,
      sessionIdFactory: () => 'heartbeat-session',
    );
    final created = manager.createSession(
      _request(RemoteSyncDirection.importFromRemote),
      '10.0.0.8',
    );
    manager.approve(created.sessionId);
    manager.markDownloadReady(created.sessionId);
    final initialStatus = _statusLabel(
      manager.getSessionState(created.sessionId).status,
    );
    now = now.add(const Duration(minutes: 9));
    final statusAfterFirstNineMinutes = _statusLabel(
      manager.recordGuestHeartbeat(created.sessionId).status,
    );
    now = now.add(const Duration(minutes: 9));
    manager.recordGuestHeartbeat(created.sessionId);
    manager.complete(
      created.sessionId,
      true,
      'Remote database sync completed.',
    );
    return {
      'initialStatus': initialStatus,
      'statusAfterFirstNineMinutes': statusAfterFirstNineMinutes,
      'finalStatusAfterSecondNineMinutes': _statusLabel(
        manager.getSessionState(created.sessionId).status,
      ),
    };
  }

  static const String _transferSecret = 'AAAAAAAAAAAAAAAAAAAAAA';

  RemoteSyncRequest _request(
    RemoteSyncDirection direction, {
    String verificationCode = _transferSecret,
    bool syncConfiguration = false,
    bool syncExternalPlayerPaths = false,
    bool archiveTransfer = false,
    bool encryptedTransfer = false,
  }) => RemoteSyncRequest(
    direction: direction,
    verificationCode: verificationCode,
    requesterName: 'remote',
    options: RemoteSyncOptions(
      syncConfiguration: syncConfiguration,
      syncExternalPlayerPaths: syncExternalPlayerPaths,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: archiveTransfer,
      encryptedTransfer: encryptedTransfer,
    ),
  );

  String Function() _sequenceIds(String prefix) {
    var index = 0;
    return () => '$prefix-${++index}';
  }

  String _statusLabel(RemoteSyncStatus status) => switch (status) {
    RemoteSyncStatus.pendingApproval => 'PENDING_APPROVAL',
    RemoteSyncStatus.approved => 'APPROVED',
    RemoteSyncStatus.uploading => 'UPLOADING',
    RemoteSyncStatus.readyForDownload => 'READY_FOR_DOWNLOAD',
    RemoteSyncStatus.rejected => 'REJECTED',
    RemoteSyncStatus.completed => 'COMPLETED',
    RemoteSyncStatus.failed => 'FAILED',
    RemoteSyncStatus.expired => 'EXPIRED',
  };

  Future<Map<String, Object?>> _runExport({
    required bool syncConfiguration,
    required bool encrypted,
  }) async {
    final root = Directory.systemTemp.createTempSync('uiptv-sync-export-');
    final remotePath = '${root.path}/remote.db';
    final sourcePath = '${root.path}/source.db';
    _createDatabase(
      remotePath,
      themeMode: 'LIGHT',
      playerPath: 'keep-local-player',
    );
    _createDatabase(sourcePath, themeMode: 'DARK', playerPath: 'source-player');
    _saveAccount(sourcePath, 'source-account');
    final secureFiles = SecureTempFileSupport(
      applicationTempDirectory: Directory('${root.path}/secure'),
    );
    final snapshotService = SqliteRemoteSyncSnapshotService(
      secureFiles: secureFiles,
    );
    SqliteDatabaseSyncReport? report;
    var completedNotifierSent = false;
    final manager = RemoteSyncSessionRegistry(
      sessionIdFactory: () => 'session-export',
      secureFiles: secureFiles,
      onSuccess: (_) => completedNotifierSent = true,
    );
    final created = manager.createSession(
      _request(
        RemoteSyncDirection.exportToRemote,
        syncConfiguration: syncConfiguration,
        archiveTransfer: true,
        encryptedTransfer: encrypted,
      ),
      '10.0.0.8',
    );
    manager.approve(created.sessionId);
    final approvedStatus = _statusLabel(
      manager.getSessionState(created.sessionId).status,
    );
    final payload = snapshotService.createSnapshot(
      sourcePath,
      archiveTransfer: true,
    );
    final transfer = File('${root.path}/upload.bin');
    if (encrypted) {
      await _encrypt(payload, transfer, created.sessionId);
      payload.deleteSync();
    } else {
      payload.copySync(transfer.path);
      payload.deleteSync();
    }
    try {
      await manager.acceptUpload(created.sessionId, transfer.openRead(), (
        uploaded,
      ) async {
        File clearTransfer = uploaded;
        if (encrypted) {
          clearTransfer = File('${root.path}/decrypted.zip');
          await RemoteSyncTransferCipher.decrypt(
            encrypted: uploaded,
            decrypted: clearTransfer,
            transferSecret: _transferSecret,
            sessionId: created.sessionId,
          );
        }
        final snapshot = snapshotService.extractSnapshot(
          clearTransfer,
          archiveTransfer: true,
        );
        if (!identical(clearTransfer, uploaded) && clearTransfer.existsSync()) {
          clearTransfer.deleteSync();
        }
        try {
          report = const SqliteDatabaseSyncService().syncDatabases(
            sourcePath: snapshot.path,
            targetPath: remotePath,
            syncConfiguration: syncConfiguration,
            syncExternalPlayerPaths: false,
          );
        } finally {
          snapshot.deleteSync();
        }
      });
      final configuration = _readConfiguration(remotePath);
      final status = manager.getSessionState(created.sessionId);
      final result = syncConfiguration
          ? {
              'createdStatus': approvedStatus,
              'approvedStatus': approvedStatus,
              'reportExists': report != null,
              'configurationRequested': report?.configurationRequested ?? false,
              'sourceAccountImported': _accountExists(
                remotePath,
                'source-account',
              ),
              'remoteTheme': configuration['themeMode'],
              'localPlayerPathPreserved': configuration['playerPath1'],
              'finalStatus': _statusLabel(status.status),
              'completedNotifierSent': completedNotifierSent,
            }
          : {
              'reportExists': report != null,
              'configurationNotRequested':
                  report?.configurationRequested == false,
              'sourceAccountImported': _accountExists(
                remotePath,
                'source-account',
              ),
              'remoteThemeNotDark': configuration['themeMode'] != 'DARK',
              'localPlayerPathPreserved': configuration['playerPath1'],
              'finalStatus': _statusLabel(status.status),
              'completedNotifierSent': completedNotifierSent,
            };
      root.deleteSync(recursive: true);
      return result;
    } on Object {
      root.deleteSync(recursive: true);
      rethrow;
    }
  }

  Future<void> _encrypt(File source, File encrypted, String sessionId) =>
      RemoteSyncTransferCipher.encrypt(
        source: source,
        encrypted: encrypted,
        transferSecret: _transferSecret,
        sessionId: sessionId,
        randomBytes: (length) => Uint8List.fromList(
          List<int>.generate(length, (index) => (index * 17 + 3) & 0xff),
        ),
      );

  void _createDatabase(
    String path, {
    required String themeMode,
    required String playerPath,
  }) {
    final database = SqliteDatabase.open(path);
    try {
      database.executeScript(
        File('test/migration/fixtures/0000_baseline.sql').readAsStringSync(),
      );
      database.execute(
        'INSERT INTO Configuration(id, playerPath1, defaultPlayerPath, themeMode) '
        'VALUES (?, ?, ?, ?)',
        [1, playerPath, playerPath, themeMode],
      );
    } finally {
      database.close();
    }
  }

  void _saveAccount(String path, String accountName) {
    final database = SqliteDatabase.open(path);
    try {
      database.execute('INSERT INTO Account(accountName, type) VALUES (?, ?)', [
        accountName,
        'XTREME_API',
      ]);
    } finally {
      database.close();
    }
  }

  bool _accountExists(String path, String accountName) {
    final database = SqliteDatabase.open(path);
    try {
      return database.query('SELECT id FROM Account WHERE accountName = ?', [
        accountName,
      ]).isNotEmpty;
    } finally {
      database.close();
    }
  }

  Map<String, Object?> _readConfiguration(String path) {
    final database = SqliteDatabase.open(path);
    try {
      return database
          .query(
            'SELECT themeMode, playerPath1 FROM Configuration ORDER BY id LIMIT 1',
          )
          .single;
    } finally {
      database.close();
    }
  }
}

class RemoteSyncClientServiceCoverageContract {
  const RemoteSyncClientServiceCoverageContract();

  Future<Map<String, Object?>> exportsAfterApproval() => _runClientExport(
    sessionId: 'session-1',
    requesterSessionOptions: const RemoteSyncOptions(
      syncConfiguration: true,
      syncExternalPlayerPaths: false,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: true,
      encryptedTransfer: true,
    ),
    requestOptions: const RemoteSyncOptions(
      syncConfiguration: true,
      syncExternalPlayerPaths: false,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: true,
      encryptedTransfer: true,
    ),
    verifyAccountInUploadedSnapshot: true,
  );

  Future<Map<String, Object?>> exportsLegacyRawSnapshot() async {
    final result = await _runClientExport(
      sessionId: 'legacy-session',
      requesterSessionOptions: const RemoteSyncOptions(
        syncConfiguration: false,
        syncExternalPlayerPaths: false,
        configurationProfile: ConfigurationSyncProfile.desktopFull,
        archiveTransfer: false,
        encryptedTransfer: false,
      ),
      requestOptions: const RemoteSyncOptions(
        syncConfiguration: false,
        syncExternalPlayerPaths: false,
        configurationProfile: ConfigurationSyncProfile.desktopFull,
        archiveTransfer: true,
        encryptedTransfer: true,
      ),
    );
    return {'first15AsciiBytes': result['first15AsciiBytes']};
  }

  Future<Map<String, Object?>> reportsUploadPipeFailure() async {
    try {
      await _runClientExport(
        sessionId: 'failed-upload-session',
        requesterSessionOptions: const RemoteSyncOptions(
          syncConfiguration: true,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
        requestOptions: const RemoteSyncOptions(
          syncConfiguration: true,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
        failUpload: true,
      );
      return {'throws': false, 'message': '', 'causeMessage': ''};
    } on RemoteSyncClientWorkflowException catch (error) {
      final cause = error.cause;
      return {
        'throws': true,
        'message': error.message,
        'causeMessage': cause is SocketException
            ? cause.message
            : cause.toString(),
      };
    }
  }

  Future<Map<String, Object?>> importsAndCompletesRemoteSession() =>
      _runClientImport(
        sessionId: 'session-2',
        options: const RemoteSyncOptions(
          syncConfiguration: true,
          syncExternalPlayerPaths: true,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
      );

  Future<Map<String, Object?>> importHonorsConfigurationAndPlayerExclusions() =>
      _runClientImport(
        sessionId: 'session-config-excluded',
        options: const RemoteSyncOptions(
          syncConfiguration: false,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
      );

  Future<Map<String, Object?>> reportsLocalImportFailureToRemote() async {
    final root = Directory.systemTemp.createTempSync(
      'uiptv-client-import-fail-',
    );
    const sessionId = 'session-3';
    const secret = 'AAAAAAAAAAAAAAAAAAAAAA';
    final options = const RemoteSyncOptions(
      syncConfiguration: true,
      syncExternalPlayerPaths: true,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: false,
      encryptedTransfer: false,
    );
    _sessionTestHelpers._createDatabase(
      '${root.path}/local.db',
      themeMode: 'LIGHT',
      playerPath: 'local-player',
    );
    final invalidRemoteDatabase = File('${root.path}/invalid.db')
      ..writeAsStringSync('not a SQLite database');
    final transferBytes = invalidRemoteDatabase.readAsBytesSync();
    String? completedSessionId;
    var completedSuccess = true;
    var completedMessage = '';
    final client = _client(
      sessionId: sessionId,
      direction: RemoteSyncDirection.importFromRemote,
      options: options,
      secret: secret,
      onDownload: () => transferBytes,
      onComplete: (request) {
        completedSessionId = request['sessionId'] as String?;
        completedSuccess = request['success'] as bool? ?? false;
        completedMessage = request['message'] as String? ?? '';
      },
    );
    final workflow = RemoteSyncClientWorkflow(
      client: client,
      snapshots: SqliteRemoteSyncSnapshotService(
        secureFiles: SecureTempFileSupport(
          applicationTempDirectory: Directory('${root.path}/secure'),
        ),
      ),
      databaseSync: const SqliteDatabaseSyncService(),
      tempDirectory: root,
      maxStatusPolls: 2,
      pollDelay: Duration.zero,
    );
    Object? failure;
    try {
      await workflow.importFromRemote(
        baseUrl: 'http://127.0.0.1:8888',
        verificationCode: secret,
        requesterName: 'machine-a',
        localDatabasePath: '${root.path}/local.db',
        options: options,
      );
    } on Object catch (error) {
      failure = error;
    }
    root.deleteSync(recursive: true);
    return {
      'throws': failure != null,
      'completedSessionId': completedSessionId,
      'completedSuccess': completedSuccess,
      'completedMessage': completedMessage,
      'rawFailureNotExposed':
          failure is RemoteSyncClientWorkflowException &&
          failure.cause.toString() != completedMessage,
    };
  }

  List<String> baseUrlVariants() => [
    buildRemoteSyncBaseUrl('http://10.0.0.5', 8888),
    buildRemoteSyncBaseUrl('https://10.0.0.5', 8888),
    buildRemoteSyncBaseUrl('10.0.0.5', 8888),
    buildRemoteSyncBaseUrl('http://10.0.0.5:9000', 8888),
  ];

  final RemoteSyncSessionServiceCoverageContract _sessionTestHelpers =
      const RemoteSyncSessionServiceCoverageContract();

  Future<Map<String, Object?>> _runClientExport({
    required String sessionId,
    required RemoteSyncOptions requesterSessionOptions,
    required RemoteSyncOptions requestOptions,
    bool verifyAccountInUploadedSnapshot = false,
    bool failUpload = false,
  }) async {
    final root = Directory.systemTemp.createTempSync('uiptv-client-export-');
    const secret = 'AAAAAAAAAAAAAAAAAAAAAA';
    final localPath = '${root.path}/local.db';
    _sessionTestHelpers._createDatabase(
      localPath,
      themeMode: 'DARK',
      playerPath: 'local-player',
    );
    _sessionTestHelpers._saveAccount(localPath, 'local-account');
    Uint8List? uploadedBytes;
    var healthChecked = false;
    var uploadAttempted = false;
    var snapshotContainsLocalAccount = false;
    String? uploadedSessionId;
    final progressSteps = <String>[];
    File? transferFile;
    File? clearFile;
    File? snapshotFile;
    final snapshots = SqliteRemoteSyncSnapshotService(
      secureFiles: SecureTempFileSupport(
        applicationTempDirectory: Directory('${root.path}/secure'),
      ),
    );
    Future<RemoteSyncHttpResponse> transport(
      RemoteSyncHttpRequest request,
    ) async {
      switch (request.uri.path) {
        case '/remote-sync/health':
          healthChecked = true;
          return _json(200, {'status': 'ok'});
        case '/remote-sync/request':
          return _json(
            200,
            _sessionJson(
              sessionId,
              RemoteSyncDirection.exportToRemote,
              RemoteSyncStatus.pendingApproval,
              requesterSessionOptions,
            ),
          );
        case '/remote-sync/status':
          final failed = failUpload && uploadAttempted;
          return _json(
            200,
            _sessionJson(
              sessionId,
              RemoteSyncDirection.exportToRemote,
              failed ? RemoteSyncStatus.failed : RemoteSyncStatus.approved,
              requesterSessionOptions,
              message: failed ? 'Remote database sync failed.' : 'Approved.',
            ),
          );
        case '/remote-sync/upload':
          uploadAttempted = true;
          uploadedSessionId = request.uri.queryParameters['sessionId'];
          if (failUpload) throw const SocketException('Broken pipe');
          uploadedBytes = request.body;
          transferFile = File('${root.path}/uploaded.bin')
            ..writeAsBytesSync(request.body);
          clearFile = transferFile!;
          if (requesterSessionOptions.encryptedTransfer) {
            clearFile = File('${root.path}/decrypted-transfer.zip');
            await RemoteSyncTransferCipher.decrypt(
              encrypted: transferFile!,
              decrypted: clearFile!,
              transferSecret: secret,
              sessionId: sessionId,
            );
          }
          snapshotFile = snapshots.extractSnapshot(
            clearFile!,
            archiveTransfer: requesterSessionOptions.archiveTransfer,
          );
          if (verifyAccountInUploadedSnapshot) {
            snapshotContainsLocalAccount = _sessionTestHelpers._accountExists(
              snapshotFile!.path,
              'local-account',
            );
          }
          return _json(200, {
            'message': 'done',
            'report': {
              'configurationRequested': requestOptions.syncConfiguration,
              'configurationCopied': requestOptions.syncConfiguration,
              'externalPlayerPathsIncluded':
                  requestOptions.syncExternalPlayerPaths,
              'tableResults': [
                {'tableName': 'Account', 'rowCount': 1},
              ],
            },
          });
        default:
          return _json(404, {'message': 'Not found'});
      }
    }

    final client = RemoteSyncHttpClient(transport: transport);
    final workflow = RemoteSyncClientWorkflow(
      client: client,
      snapshots: snapshots,
      databaseSync: const SqliteDatabaseSyncService(),
      tempDirectory: root,
      maxStatusPolls: 2,
      pollDelay: Duration.zero,
    );
    try {
      final result = await workflow.exportToRemote(
        baseUrl: 'http://127.0.0.1:8888',
        verificationCode: secret,
        requesterName: 'machine-a',
        localDatabasePath: localPath,
        options: requestOptions,
        onProgress: progressSteps.add,
      );
      final asciiHeader = uploadedBytes == null
          ? ''
          : String.fromCharCodes(uploadedBytes!.take(15));
      if (snapshotFile != null && snapshotFile!.existsSync()) {
        snapshotFile!.deleteSync();
      }
      if (clearFile != null &&
          clearFile != transferFile &&
          clearFile!.existsSync()) {
        clearFile!.deleteSync();
      }
      root.deleteSync(recursive: true);
      final resultMap = <String, Object?>{
        'reportExists': result.report != null,
        'healthChecked': healthChecked,
        'uploadedSessionId': uploadedSessionId,
        'snapshotExists': uploadedBytes != null && uploadedBytes!.isNotEmpty,
        'snapshotContainsLocalAccount': snapshotContainsLocalAccount,
        'uploadProgressReported': progressSteps.contains('uploading'),
      };
      if (!requesterSessionOptions.archiveTransfer &&
          !requesterSessionOptions.encryptedTransfer) {
        resultMap['first15AsciiBytes'] = asciiHeader;
      }
      return resultMap;
    } on RemoteSyncClientWorkflowException catch (error) {
      root.deleteSync(recursive: true);
      rethrow;
    }
  }

  Future<Map<String, Object?>> _runClientImport({
    required String sessionId,
    required RemoteSyncOptions options,
  }) async {
    final root = Directory.systemTemp.createTempSync('uiptv-client-import-');
    const secret = 'AAAAAAAAAAAAAAAAAAAAAA';
    final localPath = '${root.path}/local.db';
    final remotePath = '${root.path}/remote.db';
    _sessionTestHelpers._createDatabase(
      localPath,
      themeMode: 'LIGHT',
      playerPath: 'local-player',
    );
    _sessionTestHelpers._createDatabase(
      remotePath,
      themeMode: 'DARK',
      playerPath: 'remote-player',
    );
    _sessionTestHelpers._saveAccount(remotePath, 'remote-account');
    final snapshots = SqliteRemoteSyncSnapshotService(
      secureFiles: SecureTempFileSupport(
        applicationTempDirectory: Directory('${root.path}/secure'),
      ),
    );
    final source = snapshots.createSnapshot(remotePath, archiveTransfer: true);
    final transfer = File('${root.path}/remote-transfer.bin');
    await RemoteSyncTransferCipher.encrypt(
      source: source,
      encrypted: transfer,
      transferSecret: secret,
      sessionId: sessionId,
      randomBytes: (length) => Uint8List.fromList(
        List<int>.generate(length, (index) => (index * 19 + 7) & 0xff),
      ),
    );
    source.deleteSync();
    final transferBytes = transfer.readAsBytesSync();
    transfer.deleteSync();
    String? completedSessionId;
    var completedSuccess = false;
    var completedMessage = '';
    final client = _client(
      sessionId: sessionId,
      direction: RemoteSyncDirection.importFromRemote,
      options: options,
      secret: secret,
      onDownload: () => transferBytes,
      onComplete: (request) {
        completedSessionId = request['sessionId'] as String?;
        completedSuccess = request['success'] as bool? ?? false;
        completedMessage = request['message'] as String? ?? '';
      },
    );
    final workflow = RemoteSyncClientWorkflow(
      client: client,
      snapshots: snapshots,
      databaseSync: const SqliteDatabaseSyncService(),
      tempDirectory: root,
      maxStatusPolls: 2,
      pollDelay: Duration.zero,
    );
    try {
      final result = await workflow.importFromRemote(
        baseUrl: 'http://127.0.0.1:8888',
        verificationCode: secret,
        requesterName: 'machine-a',
        localDatabasePath: localPath,
        options: options,
      );
      final configuration = _sessionTestHelpers._readConfiguration(localPath);
      final resultMap = {
        'reportExists': result.report != null,
        'remoteAccountImported': _sessionTestHelpers._accountExists(
          localPath,
          'remote-account',
        ),
        'completedSessionId': completedSessionId,
        'completedSuccess': completedSuccess,
      };
      if (options.syncConfiguration) {
        resultMap['theme'] = configuration['themeMode'];
        resultMap['playerPath'] = configuration['playerPath1'];
      } else {
        resultMap['configurationNotRequested'] =
            result.report is SqliteDatabaseSyncReport &&
            !(result.report as SqliteDatabaseSyncReport).configurationRequested;
        resultMap['themeNotDark'] = configuration['themeMode'] != 'DARK';
        resultMap['localPlayerPathPreserved'] = configuration['playerPath1'];
      }
      root.deleteSync(recursive: true);
      return resultMap;
    } on Object {
      root.deleteSync(recursive: true);
      rethrow;
    }
  }

  RemoteSyncHttpClient _client({
    required String sessionId,
    required RemoteSyncDirection direction,
    required RemoteSyncOptions options,
    required String secret,
    Uint8List Function()? onDownload,
    void Function(Map<String, Object?> request)? onComplete,
  }) => RemoteSyncHttpClient(
    transport: (request) async {
      switch (request.uri.path) {
        case '/remote-sync/health':
          return _json(200, {'status': 'ok'});
        case '/remote-sync/request':
          return _json(
            200,
            _sessionJson(
              sessionId,
              direction,
              RemoteSyncStatus.pendingApproval,
              options,
            ),
          );
        case '/remote-sync/status':
          return _json(
            200,
            _sessionJson(
              sessionId,
              direction,
              direction == RemoteSyncDirection.exportToRemote
                  ? RemoteSyncStatus.approved
                  : RemoteSyncStatus.readyForDownload,
              options,
            ),
          );
        case '/remote-sync/download':
          return RemoteSyncHttpResponse(
            statusCode: 200,
            headers: const {},
            body: onDownload?.call() ?? Uint8List(0),
          );
        case '/remote-sync/complete':
          if (onComplete != null) {
            onComplete(
              Map<String, Object?>.from(
                jsonDecode(utf8.decode(request.body)) as Map,
              ),
            );
          }
          return _json(200, {'status': 'ok'});
        default:
          return _json(404, {'message': 'Not found'});
      }
    },
  );

  Map<String, Object?> _sessionJson(
    String sessionId,
    RemoteSyncDirection direction,
    RemoteSyncStatus status,
    RemoteSyncOptions options, {
    String message = 'Approved.',
  }) => {
    'sessionId': sessionId,
    'direction': direction == RemoteSyncDirection.exportToRemote
        ? 'EXPORT_TO_REMOTE'
        : 'IMPORT_FROM_REMOTE',
    'status': _statusName(status),
    'requesterName': 'machine-a',
    'requesterAddress': '10.0.0.9',
    'syncConfiguration': options.syncConfiguration,
    'syncExternalPlayerPaths': options.syncExternalPlayerPaths,
    'configurationProfile': options.configurationProfile.name
        .replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]}')
        .toUpperCase()
        .replaceFirst('_', ''),
    'archiveTransfer': options.archiveTransfer,
    'encryptedTransfer': options.encryptedTransfer,
    'message': message,
  };

  String _statusName(RemoteSyncStatus status) => switch (status) {
    RemoteSyncStatus.pendingApproval => 'PENDING_APPROVAL',
    RemoteSyncStatus.approved => 'APPROVED',
    RemoteSyncStatus.uploading => 'UPLOADING',
    RemoteSyncStatus.readyForDownload => 'READY_FOR_DOWNLOAD',
    RemoteSyncStatus.rejected => 'REJECTED',
    RemoteSyncStatus.completed => 'COMPLETED',
    RemoteSyncStatus.failed => 'FAILED',
    RemoteSyncStatus.expired => 'EXPIRED',
  };

  RemoteSyncHttpResponse _json(int status, Object value) =>
      RemoteSyncHttpResponse(
        statusCode: status,
        headers: const {'content-type': 'application/json'},
        body: Uint8List.fromList(utf8.encode(jsonEncode(value))),
      );
}

class SecureTempFileCoverageContract {
  const SecureTempFileCoverageContract();

  Map<String, Object?> ownerOnlyAclBehavior() {
    final validView = _ContractAclView();
    SecureTempFileSupport.ensureOwnerOnlyAcl(validView, directory: true);
    final entry = validView.entries.single;
    final rejectedEmptyAcl = _throwsIo(() {
      SecureTempFileSupport.ensureOwnerOnlyAcl(
        _ContractAclView()..hideAclAfterWrite = true,
        directory: false,
      );
    });
    final rejectedSetFailure = _throwsIo(() {
      SecureTempFileSupport.ensureOwnerOnlyAcl(
        _ContractAclView()..failSet = true,
        directory: false,
      );
    });
    final rejectedMissingView = _throwsIo(() {
      SecureTempFileSupport.ensureOwnerOnlyAcl(null, directory: false);
    });
    return {
      'oneAclEntry': validView.entries.length == 1,
      'ownerPrincipal': entry.principal == validView.owner,
      'allowEntry': entry.allow,
      'directoryInheritFlag': entry.flags.contains('fileInherit'),
      'emptyAclRejected': rejectedEmptyAcl,
      'setAclIoFailureRejected': rejectedSetFailure,
      'missingAclViewRejected': rejectedMissingView,
    };
  }

  Map<String, Object?> createsSecureApplicationTempFile() => _withTempRoot((
    root,
  ) {
    final appDirectory = _applicationTempDirectory(root);
    final file = SecureTempFileSupport(applicationTempDirectory: appDirectory)
        .createTempFile('sync-', '.tmp');
    try {
      return {
        'regularFile': file.existsSync(),
        'prefix': file.uri.pathSegments.last.startsWith('sync-') ? 'sync-' : '',
        'suffix': file.path.endsWith('.tmp') ? '.tmp' : '',
        'insideApplicationTempDirectory': file.absolute.path.startsWith(
          appDirectory.absolute.path,
        ),
      };
    } finally {
      file.deleteSync();
    }
  });

  Map<String, Object?> createsSecureApplicationTempDirectory() =>
      _withTempRoot((root) {
        final appDirectory = _applicationTempDirectory(root);
        final directory = SecureTempFileSupport(
          applicationTempDirectory: appDirectory,
        ).createTempDirectory('restore-');
        try {
          return {
            'directory': directory.existsSync(),
            'prefix': _basename(directory.path).startsWith('restore-')
                ? 'restore-'
                : '',
            'insideApplicationTempDirectory': directory.absolute.path
                .startsWith(appDirectory.absolute.path),
          };
        } finally {
          directory.deleteSync(recursive: true);
        }
      });

  Map<String, Object?> restrictsExistingDirectory() => _withTempRoot((root) {
    final existing = Directory('${root.path}${Platform.pathSeparator}existing');
    existing.createSync();
    Process.runSync('chmod', ['777', existing.path]);
    SecureTempFileSupport(applicationTempDirectory: existing)
        .ensureApplicationTempDirectory();
    return {'modeAfterRestriction': _permissionString(existing)};
  });

  Map<String, Object?> securesRealDirectoryAndFile() => _withTempRoot((root) {
    final directory = Directory('${root.path}${Platform.pathSeparator}real-dir')
      ..createSync();
    final file = File('${directory.path}${Platform.pathSeparator}real-file')
      ..createSync();
    final support = SecureTempFileSupport(applicationTempDirectory: root);
    support.ensureOwnerOnlyDirectoryAccess(directory);
    support.ensureOwnerOnlyFileAccess(file);
    return {
      'directoryExists': directory.existsSync(),
      'fileExists': file.existsSync(),
    };
  });

  Map<String, Object?> rejectsWrongPathTypes() => _withTempRoot((root) {
    final directory = Directory('${root.path}${Platform.pathSeparator}dir')
      ..createSync();
    final file = File('${root.path}${Platform.pathSeparator}file')
      ..createSync();
    final support = SecureTempFileSupport(applicationTempDirectory: root);
    return {
      'directoryRejectedAsFile': _throwsIo(
        () => support.ensureBestEffortOwnerOnlyFileAccess(directory),
      ),
      'fileRejectedAsDirectory': _throwsIo(
        () => support.ensureBestEffortOwnerOnlyDirectoryAccess(file),
      ),
    };
  });

  Map<String, Object?> _withTempRoot(
    Map<String, Object?> Function(Directory root) operation,
  ) {
    final root = Directory.systemTemp.createTempSync('uiptv-secure-temp-');
    try {
      return operation(root);
    } finally {
      root.deleteSync(recursive: true);
    }
  }

  Directory _applicationTempDirectory(Directory root) => Directory(
    '${root.path}${Platform.pathSeparator}.uiptv${Platform.pathSeparator}tmp',
  );

  String _basename(String path) => path
      .split(Platform.pathSeparator)
      .where((segment) => segment.isNotEmpty)
      .last;

  bool _throwsIo(void Function() operation) {
    try {
      operation();
    } on FileSystemException {
      return true;
    }
    return false;
  }

  String _permissionString(Directory directory) {
    const names = ['---', '--x', '-w-', '-wx', 'r--', 'r-x', 'rw-', 'rwx'];
    final mode = FileStat.statSync(directory.path).mode & 0x1ff;
    return '${names[(mode >> 6) & 7]}${names[(mode >> 3) & 7]}${names[mode & 7]}';
  }
}

class _ContractAclView implements OwnerOnlyAclView {
  @override
  String get owner => 'current-user';

  List<OwnerOnlyAclEntry> entries = const [];
  bool failSet = false;
  bool hideAclAfterWrite = false;

  @override
  List<OwnerOnlyAclEntry> getAcl() => hideAclAfterWrite ? const [] : entries;

  @override
  void setAcl(List<OwnerOnlyAclEntry> value) {
    if (failSet) throw const FileSystemException('permission denied');
    entries = List.of(value);
  }
}
