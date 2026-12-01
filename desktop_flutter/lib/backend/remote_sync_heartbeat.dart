import 'dart:typed_data';

/// Tracks the sequence number expected by a remote-sync guest heartbeat.
class RemoteSyncHeartbeat {
  const RemoteSyncHeartbeat._();

  static void handlePong({
    required Uint8List payload,
    required int awaitingSequence,
    required String sessionId,
    required void Function(String sessionId) recordGuestHeartbeat,
  }) {
    if (payload.length != 8) return;
    final sequence = ByteData.sublistView(payload).getInt64(0);
    if (sequence != awaitingSequence) return;
    try {
      recordGuestHeartbeat(sessionId);
    } on ArgumentError {
      // A closed or expired session is no longer eligible for lease renewal.
    } on StateError {
      // Ignore stale-session updates just as the server WebSocket does.
    }
  }
}
