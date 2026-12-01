import 'dart:typed_data';

import 'package:desktop_flutter/backend/remote_sync_heartbeat.dart';
import 'package:test/test.dart';

void main() {
  test('heartbeatPongIgnoresMalformedAndRecordsMatchingSequence', () {
    final recordedSessions = <String>[];

    expect(
      () => RemoteSyncHeartbeat.handlePong(
        payload: Uint8List.fromList([1]),
        awaitingSequence: 7,
        sessionId: 'session',
        recordGuestHeartbeat: recordedSessions.add,
      ),
      returnsNormally,
    );
    expect(recordedSessions, isEmpty);

    final payload = ByteData(8)..setInt64(0, 7);
    expect(
      () => RemoteSyncHeartbeat.handlePong(
        payload: payload.buffer.asUint8List(),
        awaitingSequence: 7,
        sessionId: 'session',
        recordGuestHeartbeat: recordedSessions.add,
      ),
      returnsNormally,
    );
    expect(recordedSessions, ['session']);
  });
}
