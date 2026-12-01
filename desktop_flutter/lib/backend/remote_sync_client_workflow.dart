import 'dart:io';
import 'dart:typed_data';

import 'remote_sync_client.dart';
import 'remote_sync_model.dart';
import 'remote_sync_transfer_cipher.dart';
import 'sqlite_database_sync_service.dart';
import 'sqlite_database.dart';
import 'sqlite_remote_sync_snapshot_service.dart';

class RemoteSyncClientWorkflowResult {
  const RemoteSyncClientWorkflowResult({
    required this.message,
    this.report,
    this.sessionId,
  });

  final String message;
  final Object? report;
  final String? sessionId;
}

class RemoteSyncClientWorkflowException implements Exception {
  const RemoteSyncClientWorkflowException(this.message, this.cause);

  final String message;
  final Object cause;

  @override
  String toString() => message;
}

/// Coordinates approval, snapshot transfer, and local database replacement.
class RemoteSyncClientWorkflow {
  RemoteSyncClientWorkflow({
    required this.client,
    required this.snapshots,
    required this.databaseSync,
    this.liveDatabase,
    Directory? tempDirectory,
    this.maxStatusPolls = 180,
    this.pollDelay = const Duration(milliseconds: 10),
  }) : tempDirectory = tempDirectory ?? Directory.systemTemp;

  static const String completedMessage = 'Remote database sync completed.';
  static const String failedMessage = 'Remote database sync failed.';

  final RemoteSyncHttpClient client;
  final SqliteRemoteSyncSnapshotService snapshots;
  final SqliteDatabaseSyncService databaseSync;
  final SqliteDatabase? liveDatabase;
  final Directory tempDirectory;
  final int maxStatusPolls;
  final Duration pollDelay;

  Future<RemoteSyncClientWorkflowResult> exportToRemote({
    required String baseUrl,
    required String verificationCode,
    required String requesterName,
    required String localDatabasePath,
    required RemoteSyncOptions options,
    void Function(String step)? onProgress,
  }) async {
    onProgress?.call('connecting');
    await client.checkHealth(baseUrl);
    final session = await client.createSession(
      baseUrl,
      RemoteSyncRequest(
        direction: RemoteSyncDirection.exportToRemote,
        verificationCode: verificationCode,
        requesterName: requesterName,
        options: options,
      ),
    );
    onProgress?.call('waitingForApproval');
    final approved = await _awaitReady(
      baseUrl,
      session.sessionId,
      verificationCode,
      RemoteSyncStatus.approved,
    );
    final transferOptions = approved.options;
    final directory = await tempDirectory.createTemp('uiptv-remote-export-');
    File? payload;
    File? transfer;
    try {
      onProgress?.call('creatingSnapshot');
      payload = snapshots.createSnapshot(
        localDatabasePath,
        archiveTransfer: transferOptions.archiveTransfer,
      );
      transfer = payload;
      if (transferOptions.encryptedTransfer) {
        transfer = File('${directory.path}/outbound-transfer.bin');
        await _encrypt(payload, transfer, verificationCode, session.sessionId);
      }
      onProgress?.call('uploading');
      try {
        final upload = await client.uploadSnapshot(
          baseUrl,
          session.sessionId,
          verificationCode,
          transfer,
        );
        onProgress?.call('finished');
        return RemoteSyncClientWorkflowResult(
          message: upload.message,
          report: upload.report,
          sessionId: session.sessionId,
        );
      } on Object catch (uploadFailure) {
        try {
          final failed = await client.getSessionState(
            baseUrl,
            session.sessionId,
            verificationCode,
          );
          if (failed.status == RemoteSyncStatus.failed &&
              failed.message.trim().isNotEmpty) {
            throw RemoteSyncClientWorkflowException(
              failed.message,
              uploadFailure,
            );
          }
        } on RemoteSyncClientWorkflowException {
          rethrow;
        } on Object {
          // Preserve the original transfer failure if status cannot be read.
        }
        throw RemoteSyncClientWorkflowException(
          uploadFailure is SocketException && uploadFailure.message.isNotEmpty
              ? uploadFailure.message
              : failedMessage,
          uploadFailure,
        );
      }
    } finally {
      if (transfer != null && transfer != payload && transfer.existsSync()) {
        transfer.deleteSync();
      }
      if (payload != null && payload.existsSync()) payload.deleteSync();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    }
  }

  Future<RemoteSyncClientWorkflowResult> importFromRemote({
    required String baseUrl,
    required String verificationCode,
    required String requesterName,
    required String localDatabasePath,
    required RemoteSyncOptions options,
    void Function(String step)? onProgress,
  }) async {
    onProgress?.call('connecting');
    await client.checkHealth(baseUrl);
    final session = await client.createSession(
      baseUrl,
      RemoteSyncRequest(
        direction: RemoteSyncDirection.importFromRemote,
        verificationCode: verificationCode,
        requesterName: requesterName,
        options: options,
      ),
    );
    onProgress?.call('waitingForApproval');
    final directory = await tempDirectory.createTemp('uiptv-remote-import-');
    File? downloaded;
    File? payload;
    File? snapshot;
    WebSocket? keepAlive;
    try {
      keepAlive = await client.openKeepAlive(
        baseUrl,
        session.sessionId,
        verificationCode,
      );
      await _awaitReady(
        baseUrl,
        session.sessionId,
        verificationCode,
        RemoteSyncStatus.readyForDownload,
      );
      onProgress?.call('downloading');
      downloaded = await client.downloadSnapshot(
        baseUrl,
        session.sessionId,
        verificationCode,
        destinationDirectory: directory,
      );
      payload = downloaded;
      if (session.options.encryptedTransfer) {
        payload = File('${directory.path}/decrypted-transfer.bin');
        await RemoteSyncTransferCipher.decrypt(
          encrypted: downloaded,
          decrypted: payload,
          transferSecret: verificationCode,
          sessionId: session.sessionId,
        );
      }
      snapshot = snapshots.extractSnapshot(
        payload,
        archiveTransfer: session.options.archiveTransfer,
      );
      onProgress?.call('applyingSync');
      final openDatabase = liveDatabase;
      final report = openDatabase == null
          ? databaseSync.syncDatabases(
              sourcePath: snapshot.path,
              targetPath: localDatabasePath,
              syncConfiguration: options.syncConfiguration,
              syncExternalPlayerPaths: options.syncExternalPlayerPaths,
            )
          : databaseSync.syncDatabaseInto(
              sourcePath: snapshot.path,
              target: openDatabase,
              syncConfiguration: options.syncConfiguration,
              syncExternalPlayerPaths: options.syncExternalPlayerPaths,
            );
      onProgress?.call('completingRemote');
      await client.completeSession(
        baseUrl,
        session.sessionId,
        verificationCode,
        success: true,
        message: completedMessage,
      );
      onProgress?.call('finished');
      return RemoteSyncClientWorkflowResult(
        message: completedMessage,
        report: report,
        sessionId: session.sessionId,
      );
    } on Object catch (error) {
      try {
        await client.completeSession(
          baseUrl,
          session.sessionId,
          verificationCode,
          success: false,
          message: failedMessage,
        );
      } on Object {
        // The local import error remains the primary failure.
      }
      throw RemoteSyncClientWorkflowException(failedMessage, error);
    } finally {
      try {
        await keepAlive?.close();
      } on Object {
        // The transfer result remains primary if closing the socket fails.
      }
      if (snapshot != null && snapshot.existsSync()) snapshot.deleteSync();
      if (payload != null && payload != downloaded && payload.existsSync()) {
        payload.deleteSync();
      }
      if (downloaded != null && downloaded.existsSync()) {
        downloaded.deleteSync();
      }
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    }
  }

  Future<RemoteSyncSessionState> _awaitReady(
    String baseUrl,
    String sessionId,
    String secret,
    RemoteSyncStatus expected,
  ) async {
    for (var attempt = 0; attempt < maxStatusPolls; attempt++) {
      final state = await client.getSessionState(baseUrl, sessionId, secret);
      if (state.status == expected ||
          state.status == RemoteSyncStatus.completed) {
        return state;
      }
      if ({
        RemoteSyncStatus.failed,
        RemoteSyncStatus.rejected,
        RemoteSyncStatus.expired,
      }.contains(state.status)) {
        throw HttpException(state.message);
      }
      await Future<void>.delayed(pollDelay);
    }
    throw const HttpException(
      'Timed out while waiting for remote sync approval',
    );
  }

  Future<void> _encrypt(
    File source,
    File encrypted,
    String secret,
    String sessionId,
  ) => RemoteSyncTransferCipher.encrypt(
    source: source,
    encrypted: encrypted,
    transferSecret: secret,
    sessionId: sessionId,
    randomBytes: (length) => Uint8List.fromList(
      List<int>.generate(length, (index) => (index * 13 + 5) & 0xff),
    ),
  );
}
