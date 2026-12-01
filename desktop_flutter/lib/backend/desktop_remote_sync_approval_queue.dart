import 'remote_sync_model.dart';

class DesktopRemoteSyncApprovalRequest {
  const DesktopRemoteSyncApprovalRequest({
    required this.sessionId,
    required this.direction,
    required this.verificationCode,
    required this.requesterName,
    required this.requesterAddress,
    required this.options,
  });

  final String sessionId;
  final RemoteSyncDirection direction;
  final String verificationCode;
  final String requesterName;
  final String requesterAddress;
  final RemoteSyncOptions options;
}

class DesktopRemoteSyncApprovalQueue {
  final Map<
    String,
    ({DesktopRemoteSyncApprovalRequest request, void Function(bool) decision})
  >
  _pending = {};

  Set<String> get pendingSessionIds => Set.unmodifiable(_pending.keys);

  bool remove(String sessionId) => _pending.remove(sessionId) != null;

  void requestApproval(
    DesktopRemoteSyncApprovalRequest request,
    void Function(bool approved) decision,
  ) {
    _pending[request.sessionId] = (request: request, decision: decision);
  }

  Map<String, Object?> incoming() {
    final approval = _pending.isEmpty ? null : _pending.values.first;
    return {
      'notification': const <String, Object?>{},
      if (approval != null)
        'approval': {
          'sessionId': approval.request.sessionId,
          'message': _message(approval.request),
        },
    };
  }

  bool decide({required String sessionId, required bool approved}) {
    final pending = _pending.remove(sessionId);
    if (pending == null) return false;
    pending.decision(approved);
    return true;
  }

  String _message(DesktopRemoteSyncApprovalRequest request) {
    final direction = request.direction == RemoteSyncDirection.exportToRemote
        ? 'Export to remote'
        : 'Import from remote';
    final configuration = request.options.syncConfiguration ? 'yes' : 'no';
    final paths = request.options.syncExternalPlayerPaths ? 'yes' : 'no';
    return '$direction requested by ${request.requesterName} '
        '(${request.requesterAddress}). Verification code: '
        '${request.verificationCode}. Sync configuration: $configuration. '
        'Sync external player paths: $paths.';
  }
}
