import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'remote_sync_model.dart';
import 'secure_temp_file_support.dart';

class RemoteSyncTransferTooLargeException implements Exception {
  const RemoteSyncTransferTooLargeException(this.limitBytes);

  final int limitBytes;

  @override
  String toString() =>
      'Remote sync transfer exceeds the maximum allowed size of $limitBytes bytes';
}

class RemoteSyncSessionRegistry {
  RemoteSyncSessionRegistry({
    DateTime Function()? clock,
    this._sessionIdFactory,
    this.maxSessions = 128,
    this.maxSessionsPerPeer = 5,
    this.approvalTtl = const Duration(minutes: 2),
    this.transferTtl = const Duration(minutes: 10),
    this.maxTransferLifetime = const Duration(hours: 2),
    SecureTempFileSupport? secureFiles,
    this.onSuccess,
    this.onFailure,
    this.onSessionCreated,
  }) : _clock = clock ?? DateTime.now,
       _secureFiles = secureFiles ?? SecureTempFileSupport();

  static const int maxTransferBytes = 256 * 1024 * 1024;

  final DateTime Function() _clock;
  final String Function()? _sessionIdFactory;
  final int maxSessions;
  final int maxSessionsPerPeer;
  final Duration approvalTtl;
  final Duration transferTtl;
  final Duration maxTransferLifetime;
  final SecureTempFileSupport _secureFiles;
  final void Function(String message)? onSuccess;
  final void Function(String message)? onFailure;
  final void Function(RemoteSyncSessionState state)? onSessionCreated;
  final Map<String, _Session> _sessions = {};
  int _idSequence = 0;

  RemoteSyncSessionState createSession(
    RemoteSyncRequest request,
    String? requesterAddress,
  ) {
    _validateRequest(request);
    final now = _clock();
    _prune(now);
    final peer = requesterAddress?.trim().isNotEmpty == true
        ? requesterAddress!.trim()
        : 'unknown';
    final activeForPeer = _sessions.values
        .where(
          (session) => session.requesterAddress == peer && !session.terminal,
        )
        .length;
    if (activeForPeer >= maxSessionsPerPeer ||
        _sessions.length >= maxSessions) {
      throw StateError('Remote sync is temporarily busy. Try again later.');
    }
    final id =
        _sessionIdFactory?.call() ??
        '${now.microsecondsSinceEpoch}-${++_idSequence}-${Random.secure().nextInt(1 << 32)}';
    final session = _Session(
      id: id,
      direction: request.direction,
      secret: request.verificationCode,
      requesterName: request.requesterName.trim().isEmpty
          ? peer
          : request.requesterName.trim(),
      requesterAddress: peer,
      options: request.options,
      expiresAt: now.add(approvalTtl),
    );
    _sessions[id] = session;
    final state = session.publicState;
    onSessionCreated?.call(state);
    return state;
  }

  RemoteSyncSessionState getSessionState(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    return session.publicState;
  }

  bool isSessionSecretValid(String? sessionId, String? candidateSecret) {
    if (candidateSecret == null || candidateSecret.trim().isEmpty) return false;
    final session = _sessions[sessionId?.trim() ?? ''];
    if (session == null) return false;
    _expireIfNeeded(session);
    return _constantTimeEquals(session.secret, candidateSecret);
  }

  RemoteSyncSessionState approve(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    if (session.status != RemoteSyncStatus.pendingApproval) {
      return session.publicState;
    }
    final now = _clock();
    session.status = RemoteSyncStatus.approved;
    session.message = session.direction == RemoteSyncDirection.importFromRemote
        ? 'Approved. Preparing snapshot.'
        : 'Approved. Ready for upload.';
    session.maximumExpiresAt = now.add(maxTransferLifetime);
    session.expiresAt = now.add(transferTtl);
    return session.publicState;
  }

  RemoteSyncSessionState markDownloadReady(String sessionId, {File? snapshot}) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    session._require(
      RemoteSyncDirection.importFromRemote,
      RemoteSyncStatus.approved,
    );
    session.status = RemoteSyncStatus.readyForDownload;
    session.message = 'Approved. Snapshot ready.';
    session.expiresAt = _renewedExpiry(session, _clock());
    session.snapshotFile = snapshot;
    return session.publicState;
  }

  Future<RemoteSyncSessionState> approveAndPrepareImport(
    String sessionId,
    Future<File> Function() prepareSnapshot,
  ) async {
    final approved = approve(sessionId);
    if (approved.direction != RemoteSyncDirection.importFromRemote) {
      throw StateError(
        'Only remote import sessions prepare a download snapshot',
      );
    }
    File? snapshot;
    try {
      snapshot = await prepareSnapshot();
      final session = _requireSession(sessionId);
      _expireIfNeeded(session);
      if (session.status != RemoteSyncStatus.approved) {
        snapshot.deleteSync();
        return session.publicState;
      }
      return markDownloadReady(sessionId, snapshot: snapshot);
    } on Object {
      if (snapshot != null && snapshot.existsSync()) snapshot.deleteSync();
      fail(sessionId, 'Remote database sync failed.');
      rethrow;
    }
  }

  File getDownloadSnapshot(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    session._require(
      RemoteSyncDirection.importFromRemote,
      RemoteSyncStatus.readyForDownload,
    );
    final snapshot = session.snapshotFile;
    if (snapshot == null || !snapshot.existsSync()) {
      throw StateError('Remote sync download snapshot is unavailable');
    }
    return snapshot;
  }

  RemoteSyncSessionState recordGuestHeartbeat(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    if (session.direction != RemoteSyncDirection.importFromRemote) {
      throw StateError('Only remote import sessions accept guest heartbeats');
    }
    if (session.status == RemoteSyncStatus.pendingApproval) {
      return session.publicState;
    }
    if (session.status != RemoteSyncStatus.approved &&
        session.status != RemoteSyncStatus.readyForDownload) {
      throw StateError('Remote sync session is not active');
    }
    session.expiresAt = _renewedExpiry(session, _clock());
    return session.publicState;
  }

  void beginUpload(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    session._require(
      RemoteSyncDirection.exportToRemote,
      RemoteSyncStatus.approved,
    );
    session.status = RemoteSyncStatus.uploading;
    session.message = 'Upload in progress.';
    session.expiresAt = _clock().add(transferTtl);
  }

  Future<File> copyBounded(
    Stream<List<int>> input,
    File destination, {
    int maxBytes = maxTransferBytes,
  }) async {
    if (maxBytes < 0) throw ArgumentError.value(maxBytes, 'maxBytes');
    await destination.parent.create(recursive: true);
    final output = destination.openWrite();
    var total = 0;
    try {
      await for (final chunk in input) {
        if (chunk.length > maxBytes - total) {
          throw RemoteSyncTransferTooLargeException(maxBytes);
        }
        output.add(chunk);
        total += chunk.length;
      }
      await output.flush();
      return destination;
    } finally {
      await output.close();
    }
  }

  Future<void> acceptUpload(
    String sessionId,
    Stream<List<int>> input,
    Future<void> Function(File transfer) processTransfer, {
    int maxBytes = maxTransferBytes,
  }) async {
    beginUpload(sessionId);
    File? transfer;
    try {
      transfer = _secureFiles.createTempFile('uiptv-remote-upload-', '.bin');
      await copyBounded(input, transfer, maxBytes: maxBytes);
      await processTransfer(transfer);
      complete(sessionId, true, 'Remote database sync completed.');
    } on Object {
      fail(sessionId, 'Remote database sync failed.');
      rethrow;
    } finally {
      if (transfer != null && transfer.existsSync()) transfer.deleteSync();
    }
  }

  void complete(String sessionId, bool success, String message) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    if (session.direction == RemoteSyncDirection.importFromRemote) {
      session._require(
        RemoteSyncDirection.importFromRemote,
        RemoteSyncStatus.readyForDownload,
      );
    } else if (session.status != RemoteSyncStatus.uploading) {
      throw StateError('Remote sync session is not uploading');
    }
    session.status = success
        ? RemoteSyncStatus.completed
        : RemoteSyncStatus.failed;
    session.message = message.trim().isEmpty
        ? success
              ? 'Remote database sync completed.'
              : 'Remote database sync failed.'
        : message;
    session.terminalAt = _clock();
    if (session.direction == RemoteSyncDirection.importFromRemote) {
      _deleteSnapshot(session);
    }
    if (success) {
      onSuccess?.call(session.message);
    } else {
      onFailure?.call(session.message);
    }
  }

  void fail(String sessionId, String message) {
    final session = _requireSession(sessionId);
    session.status = RemoteSyncStatus.failed;
    session.message = message.trim().isEmpty ? 'Remote sync failed.' : message;
    session.terminalAt = _clock();
    _deleteSnapshot(session);
    onFailure?.call(session.message);
  }

  void reject(String sessionId) {
    final session = _requireSession(sessionId);
    _expireIfNeeded(session);
    if (session.status != RemoteSyncStatus.pendingApproval) return;
    session.status = RemoteSyncStatus.rejected;
    session.message = 'Remote sync request rejected.';
    session.terminalAt = _clock();
    _deleteSnapshot(session);
  }

  void _validateRequest(RemoteSyncRequest request) {
    if (!RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(request.verificationCode)) {
      throw ArgumentError(
        'verificationCode must be a 128-bit URL-safe transfer secret',
      );
    }
  }

  DateTime _renewedExpiry(_Session session, DateTime now) {
    final maxExpiry = session.maximumExpiresAt;
    if (maxExpiry == null || !now.isBefore(maxExpiry)) {
      session.status = RemoteSyncStatus.expired;
      session.message = 'Remote sync request expired.';
      session.terminalAt = now;
      return now;
    }
    final renewed = now.add(transferTtl);
    return renewed.isAfter(maxExpiry) ? maxExpiry : renewed;
  }

  void _expireIfNeeded(_Session session) {
    if (session.status == RemoteSyncStatus.uploading ||
        session.terminal ||
        !_clock().isAfter(session.expiresAt)) {
      return;
    }
    session.status = RemoteSyncStatus.expired;
    session.message = 'Remote sync request expired.';
    session.terminalAt = _clock();
    _deleteSnapshot(session);
  }

  void _prune(DateTime now) {
    final expiredIds = <String>[];
    for (final session in _sessions.values) {
      _expireIfNeeded(session);
      final terminalAt = session.terminalAt;
      if (terminalAt != null &&
          !now.isBefore(terminalAt.add(const Duration(minutes: 10)))) {
        expiredIds.add(session.id);
      }
    }
    for (final id in expiredIds) {
      _sessions.remove(id);
    }
  }

  void _deleteSnapshot(_Session session) {
    final snapshot = session.snapshotFile;
    if (snapshot != null && snapshot.existsSync()) snapshot.deleteSync();
    session.snapshotFile = null;
  }

  _Session _requireSession(String sessionId) {
    final session = _sessions[sessionId.trim()];
    if (session == null) throw ArgumentError('Remote sync session not found');
    return session;
  }

  bool _constantTimeEquals(String expected, String candidate) {
    final left = expected.codeUnits;
    final right = candidate.codeUnits;
    var difference = left.length ^ right.length;
    final length = max(left.length, right.length);
    for (var index = 0; index < length; index++) {
      difference |=
          (index < left.length ? left[index] : 0) ^
          (index < right.length ? right[index] : 0);
    }
    return difference == 0;
  }
}

class _Session {
  _Session({
    required this.id,
    required this.direction,
    required this.secret,
    required this.requesterName,
    required this.requesterAddress,
    required this.options,
    required this.expiresAt,
  });

  final String id;
  final RemoteSyncDirection direction;
  final String secret;
  final String requesterName;
  final String requesterAddress;
  final RemoteSyncOptions options;
  RemoteSyncStatus status = RemoteSyncStatus.pendingApproval;
  String message = 'Awaiting approval.';
  DateTime expiresAt;
  DateTime? maximumExpiresAt;
  DateTime? terminalAt;
  File? snapshotFile;
  bool get terminal => const {
    RemoteSyncStatus.rejected,
    RemoteSyncStatus.completed,
    RemoteSyncStatus.failed,
    RemoteSyncStatus.expired,
  }.contains(status);

  RemoteSyncSessionState get publicState => RemoteSyncSessionState(
    sessionId: id,
    direction: direction,
    status: status,
    verificationCode: secret,
    requesterName: requesterName,
    requesterAddress: requesterAddress,
    options: options,
    message: message,
  );

  void _require(
    RemoteSyncDirection expectedDirection,
    RemoteSyncStatus expectedStatus,
  ) {
    if (direction != expectedDirection) {
      throw StateError('Remote sync session direction mismatch');
    }
    if (status != expectedStatus) {
      throw StateError('Remote sync session is not ready');
    }
  }
}
