import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

enum RemoteSyncDirection { exportToRemote, importFromRemote }

extension RemoteSyncDirectionUpload on RemoteSyncDirection {
  bool uploadsToRemote() => this == RemoteSyncDirection.exportToRemote;
}

enum ConfigurationSyncProfile { desktopFull, androidPortable }

enum RemoteSyncStatus {
  pendingApproval,
  approved,
  uploading,
  readyForDownload,
  rejected,
  completed,
  failed,
  expired,
}

class RemoteSyncOptions {
  const RemoteSyncOptions({
    required this.syncConfiguration,
    required this.syncExternalPlayerPaths,
    required this.configurationProfile,
    required this.archiveTransfer,
    required this.encryptedTransfer,
  });

  final bool syncConfiguration;
  final bool syncExternalPlayerPaths;
  final ConfigurationSyncProfile configurationProfile;
  final bool archiveTransfer;
  final bool encryptedTransfer;
}

class RemoteSyncRequest {
  const RemoteSyncRequest({
    required this.direction,
    required this.verificationCode,
    required this.requesterName,
    required this.options,
  });

  final RemoteSyncDirection direction;
  final String verificationCode;
  final String requesterName;
  final RemoteSyncOptions options;
}

class RemoteSyncSessionState {
  const RemoteSyncSessionState({
    required this.sessionId,
    required this.direction,
    required this.status,
    required this.verificationCode,
    required this.requesterName,
    required this.requesterAddress,
    required this.options,
    required this.message,
  });

  final String sessionId;
  final RemoteSyncDirection direction;
  final RemoteSyncStatus status;
  final String verificationCode;
  final String requesterName;
  final String requesterAddress;
  final RemoteSyncOptions options;
  final String message;
}

class RemoteSyncJson {
  const RemoteSyncJson._();

  static Map<String, Object?> toRequest(RemoteSyncRequest request) => {
    'direction': _directionName(request.direction),
    'verificationCode': request.verificationCode,
    'requesterName': request.requesterName,
    ..._optionsToJson(request.options),
  };

  static RemoteSyncRequest parseRequest(Map<String, Object?> json) =>
      RemoteSyncRequest(
        direction: _parseDirection(
          json['direction'],
          defaultValue: RemoteSyncDirection.exportToRemote,
        ),
        verificationCode: _sanitizeUserText(_string(json['verificationCode'])),
        requesterName: _sanitizeUserText(_string(json['requesterName'])),
        options: _parseOptions(json),
      );

  static Map<String, Object?> toSessionState(RemoteSyncSessionState state) => {
    'sessionId': state.sessionId,
    'direction': _directionName(state.direction),
    'status': _statusName(state.status),
    'requesterName': state.requesterName,
    'requesterAddress': state.requesterAddress,
    ..._optionsToJson(state.options),
    'message': state.message,
  };

  static RemoteSyncSessionState parseSessionState(Map<String, Object?> json) =>
      RemoteSyncSessionState(
        sessionId: _string(json['sessionId']),
        direction: _parseDirection(
          json['direction'],
          defaultValue: RemoteSyncDirection.exportToRemote,
        ),
        status: _parseStatus(
          json['status'],
          defaultValue: RemoteSyncStatus.failed,
        ),
        verificationCode: _string(json['verificationCode']),
        requesterName: _string(json['requesterName']),
        requesterAddress: _string(json['requesterAddress']),
        options: _parseOptions(json),
        message: _string(json['message']),
      );

  static Map<String, Object?> _optionsToJson(RemoteSyncOptions options) => {
    'syncConfiguration': options.syncConfiguration,
    'syncExternalPlayerPaths': options.syncExternalPlayerPaths,
    'configurationProfile': _profileName(options.configurationProfile),
    'archiveTransfer': options.archiveTransfer,
    'encryptedTransfer': options.encryptedTransfer,
  };

  static RemoteSyncOptions _parseOptions(Map<String, Object?> json) =>
      RemoteSyncOptions(
        syncConfiguration: json['syncConfiguration'] == true,
        syncExternalPlayerPaths: json['syncExternalPlayerPaths'] == true,
        configurationProfile: _parseProfile(json['configurationProfile']),
        archiveTransfer: json['archiveTransfer'] == true,
        encryptedTransfer: json['encryptedTransfer'] == true,
      );

  static String _directionName(RemoteSyncDirection value) => switch (value) {
    RemoteSyncDirection.exportToRemote => 'EXPORT_TO_REMOTE',
    RemoteSyncDirection.importFromRemote => 'IMPORT_FROM_REMOTE',
  };

  static String _profileName(ConfigurationSyncProfile value) => switch (value) {
    ConfigurationSyncProfile.desktopFull => 'DESKTOP_FULL',
    ConfigurationSyncProfile.androidPortable => 'ANDROID_PORTABLE',
  };

  static String _statusName(RemoteSyncStatus value) => switch (value) {
    RemoteSyncStatus.pendingApproval => 'PENDING_APPROVAL',
    RemoteSyncStatus.approved => 'APPROVED',
    RemoteSyncStatus.uploading => 'UPLOADING',
    RemoteSyncStatus.readyForDownload => 'READY_FOR_DOWNLOAD',
    RemoteSyncStatus.rejected => 'REJECTED',
    RemoteSyncStatus.completed => 'COMPLETED',
    RemoteSyncStatus.failed => 'FAILED',
    RemoteSyncStatus.expired => 'EXPIRED',
  };

  static RemoteSyncDirection _parseDirection(
    Object? value, {
    required RemoteSyncDirection defaultValue,
  }) {
    if (value == null || value == '') return defaultValue;
    return switch (value) {
      'EXPORT_TO_REMOTE' => RemoteSyncDirection.exportToRemote,
      'IMPORT_FROM_REMOTE' => RemoteSyncDirection.importFromRemote,
      _ => throw ArgumentError.value(value, 'direction'),
    };
  }

  static RemoteSyncStatus _parseStatus(
    Object? value, {
    required RemoteSyncStatus defaultValue,
  }) {
    if (value == null || value == '') return defaultValue;
    for (final status in RemoteSyncStatus.values) {
      if (_statusName(status) == value) return status;
    }
    throw ArgumentError.value(value, 'status');
  }

  static ConfigurationSyncProfile _parseProfile(Object? value) =>
      switch (value) {
        'ANDROID_PORTABLE' => ConfigurationSyncProfile.androidPortable,
        'DESKTOP_FULL' => ConfigurationSyncProfile.desktopFull,
        _ => ConfigurationSyncProfile.desktopFull,
      };

  static String _string(Object? value) => value is String ? value : '';

  static String _sanitizeUserText(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#x27;');
}

class RemoteSyncVerificationCodeGenerator {
  const RemoteSyncVerificationCodeGenerator._();

  static String createTransferSecret() {
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
