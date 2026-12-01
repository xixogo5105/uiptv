import 'dart:io';

import 'package:desktop_flutter/backend/remote_sync_application_service.dart';
import 'package:desktop_flutter/backend/remote_sync_client.dart';
import 'package:desktop_flutter/backend/remote_sync_model.dart';
import 'package:test/test.dart';

void main() {
  group('RemoteSyncApplicationServiceTest', () {
    test('singletonFacadeDelegatesToSessionService', () {
      final delegate = _RejectedSessions();
      final service = RemoteSyncApplicationService(sessions: delegate);
      const request = RemoteSyncRequest(
        direction: RemoteSyncDirection.exportToRemote,
        verificationCode: 'AAAAAAAAAAAAAAAAAAAAAA',
        requesterName: 'Laptop',
        options: RemoteSyncOptions(
          syncConfiguration: true,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
      );

      final created = service.createSession(request, '127.0.0.1');
      final fetched = service.getSessionState(created.sessionId);

      expect(delegate.receivedRequest, same(request));
      expect(delegate.receivedAddress, '127.0.0.1');
      expect(created.sessionId, fetched.sessionId);
      expect(fetched.status, RemoteSyncStatus.rejected);
      expect(
        () => service.acceptUpload(created.sessionId, [1]),
        throwsA(isA<StateError>()),
      );
      expect(
        () => service.getDownloadSnapshot(created.sessionId),
        throwsA(isA<StateError>()),
      );
      expect(
        () => service.completeImport(created.sessionId, false, 'failed'),
        throwsA(isA<StateError>()),
      );
      expect(
        service.getSessionState(created.sessionId).status,
        RemoteSyncStatus.rejected,
      );
    });

    test('singletonFacadeDelegatesSuccessfulUploadAndDownloadCalls', () {
      final result = RemoteSyncExecutionResult(message: 'uploaded');
      final snapshot = File('snapshot.db');
      final delegate = _SuccessfulTransfer(result, snapshot);
      final service = RemoteSyncApplicationService(sessions: delegate);

      expect(service.acceptUpload('session', [1]), same(result));
      expect(service.getDownloadSnapshot('session'), same(snapshot));
      expect(delegate.uploadedSessionId, 'session');
      expect(delegate.uploadedBody, [1]);
      expect(delegate.downloadSessionId, 'session');
    });
  });
}

class _RejectedSessions implements RemoteSyncSessionDelegate {
  RemoteSyncRequest? receivedRequest;
  String? receivedAddress;
  late final state = RemoteSyncSessionState(
    sessionId: 'session-1',
    direction: RemoteSyncDirection.exportToRemote,
    status: RemoteSyncStatus.rejected,
    verificationCode: 'AAAAAAAAAAAAAAAAAAAAAA',
    requesterName: 'Laptop',
    requesterAddress: '127.0.0.1',
    options: const RemoteSyncOptions(
      syncConfiguration: true,
      syncExternalPlayerPaths: false,
      configurationProfile: ConfigurationSyncProfile.desktopFull,
      archiveTransfer: true,
      encryptedTransfer: true,
    ),
    message: 'rejected',
  );

  @override
  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  ) {
    receivedRequest = request;
    receivedAddress = requesterAddress;
    return state;
  }

  @override
  RemoteSyncSessionState getSessionState(String sessionId) => state;

  @override
  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) => state;

  @override
  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body) =>
      throw StateError('Session was rejected');

  @override
  File getDownloadSnapshot(String sessionId) =>
      throw StateError('Session was rejected');

  @override
  void completeImport(String sessionId, bool success, String message) =>
      throw StateError('Session was rejected');
}

class _SuccessfulTransfer implements RemoteSyncSessionDelegate {
  _SuccessfulTransfer(this.result, this.snapshot);

  final RemoteSyncExecutionResult result;
  final File snapshot;
  String? uploadedSessionId;
  List<int>? uploadedBody;
  String? downloadSessionId;

  @override
  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body) {
    uploadedSessionId = sessionId;
    uploadedBody = body;
    return result;
  }

  @override
  File getDownloadSnapshot(String sessionId) {
    downloadSessionId = sessionId;
    return snapshot;
  }

  @override
  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  ) => throw UnimplementedError();

  @override
  RemoteSyncSessionState getSessionState(String sessionId) =>
      throw UnimplementedError();

  @override
  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) =>
      throw UnimplementedError();

  @override
  void completeImport(String sessionId, bool success, String message) =>
      throw UnimplementedError();
}
