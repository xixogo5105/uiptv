import 'dart:io';

import 'remote_sync_client.dart';
import 'remote_sync_model.dart';

abstract interface class RemoteSyncSessionDelegate {
  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  );

  RemoteSyncSessionState getSessionState(String sessionId);

  RemoteSyncSessionState recordGuestHeartbeat(String sessionId);

  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body);

  File getDownloadSnapshot(String sessionId);

  void completeImport(String sessionId, bool success, String message);
}

class RemoteSyncApplicationService {
  const RemoteSyncApplicationService({required this.sessions});

  final RemoteSyncSessionDelegate sessions;

  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String requesterAddress,
  ) => sessions.createSession(request, requesterAddress);

  RemoteSyncSessionState getSessionState(String sessionId) =>
      sessions.getSessionState(sessionId);

  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) =>
      sessions.recordGuestHeartbeat(sessionId);

  RemoteSyncExecutionResult acceptUpload(String sessionId, List<int> body) =>
      sessions.acceptUpload(sessionId, body);

  File getDownloadSnapshot(String sessionId) =>
      sessions.getDownloadSnapshot(sessionId);

  void completeImport(String sessionId, bool success, String message) =>
      sessions.completeImport(sessionId, success, message);
}
