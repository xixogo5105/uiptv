import 'package:desktop_flutter/backend/remote_sync_model.dart';
import 'package:test/test.dart';

void main() {
  group('RemoteSyncDirectionTest', () {
    test('uploadsToRemoteOnlyForExportDirection', () {
      expect(RemoteSyncDirection.exportToRemote.uploadsToRemote(), isTrue);
      expect(RemoteSyncDirection.importFromRemote.uploadsToRemote(), isFalse);
    });
  });

  group('RemoteSyncJsonTest', () {
    test('requestJsonRoundTripsAndroidPortableConfigurationProfile', () {
      const request = RemoteSyncRequest(
        direction: RemoteSyncDirection.importFromRemote,
        verificationCode: 'AAAAAAAAAAAAAAAAAAAAAA',
        requesterName: 'UIPTV Android',
        options: RemoteSyncOptions(
          syncConfiguration: true,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.androidPortable,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
      );

      final parsed = RemoteSyncJson.parseRequest(
        RemoteSyncJson.toRequest(request),
      );
      expect(parsed.options.syncConfiguration, isTrue);
      expect(parsed.options.syncExternalPlayerPaths, isFalse);
      expect(
        parsed.options.configurationProfile,
        ConfigurationSyncProfile.androidPortable,
      );
      expect(parsed.options.archiveTransfer, isTrue);
      expect(parsed.options.encryptedTransfer, isTrue);
    });

    test('requestJsonDefaultsUnknownConfigurationProfileToDesktopFull', () {
      final parsed = RemoteSyncJson.parseRequest({
        'direction': 'IMPORT_FROM_REMOTE',
        'verificationCode': 'AAAAAAAAAAAAAAAAAAAAAA',
        'requesterName': 'UIPTV Android',
        'syncConfiguration': true,
        'syncExternalPlayerPaths': false,
        'configurationProfile': 'NOT_A_PROFILE',
      });

      expect(
        parsed.options.configurationProfile,
        ConfigurationSyncProfile.desktopFull,
      );
      expect(parsed.options.archiveTransfer, isFalse);
      expect(parsed.options.encryptedTransfer, isFalse);
    });

    test('sessionStatusDoesNotExposeTransferSecret', () {
      const state = RemoteSyncSessionState(
        sessionId: 'session-id',
        direction: RemoteSyncDirection.importFromRemote,
        status: RemoteSyncStatus.pendingApproval,
        verificationCode: 'high-entropy-secret',
        requesterName: 'UIPTV Android',
        requesterAddress: '127.0.0.1',
        options: RemoteSyncOptions(
          syncConfiguration: false,
          syncExternalPlayerPaths: false,
          configurationProfile: ConfigurationSyncProfile.desktopFull,
          archiveTransfer: true,
          encryptedTransfer: true,
        ),
        message: 'Waiting for approval',
      );

      final json = RemoteSyncJson.toSessionState(state);
      expect(json, isNot(contains('verificationCode')));
      expect(RemoteSyncJson.parseSessionState(json).verificationCode, '');
    });
  });

  group('VerificationCodeGeneratorTest', () {
    test('transferSecretHas128BitsOfUrlSafeRandomMaterial', () {
      final first = RemoteSyncVerificationCodeGenerator.createTransferSecret();
      final second = RemoteSyncVerificationCodeGenerator.createTransferSecret();

      expect(first, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      expect(second, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      expect(first, isNot(second));
    });
  });
}
