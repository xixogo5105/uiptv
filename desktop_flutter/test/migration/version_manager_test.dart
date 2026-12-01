import 'package:desktop_flutter/backend/version_manager.dart';
import 'package:test/test.dart';

void main() {
  group('VersionManagerTest', () {
    test('readsBuildVersionFromClasspathResource', () {
      expect(DesktopVersionManager.getCurrentVersion(), isNot('N/A'));
      expect(
        DesktopVersionManager.releaseUrl,
        'https://github.com/xixogo5105/uiptv/releases/latest',
      );
    });

    test('repeatedReadsStayConsistent', () {
      expect(
        DesktopVersionManager.getCurrentVersion(),
        DesktopVersionManager.getCurrentVersion(),
      );
      expect(
        DesktopVersionManager.releaseUrl,
        DesktopVersionManager.releaseUrl,
      );
    });

    test('resolveVersion_skipsUnresolvedPlaceholderValues', () {
      expect(
        DesktopVersionManager.resolveVersion([
          r'${project.version}',
          null,
          '0.1.8',
        ]),
        '0.1.8',
      );
      expect(
        DesktopVersionManager.resolveVersion([r'${project.version}', '', null]),
        'N/A',
      );
      expect(DesktopVersionManager.isResolvedVersionValue('0.1.10'), isTrue);
      expect(
        DesktopVersionManager.isResolvedVersionValue(r'${project.version}'),
        isFalse,
      );
    });

    test('missingVersionMetadataFallsBackToNa', () {
      final currentVersion = DesktopVersionManager.getCurrentVersion();
      final metadata = DesktopVersionManager.resolveMetadata(
        resourceVersion: null,
        packageVersion: null,
        mavenVersion: null,
        localProjectVersion: currentVersion,
        releaseDescription: null,
      );

      expect(metadata.version, currentVersion);
      expect(
        DesktopVersionManager.releaseUrl,
        'https://github.com/xixogo5105/uiptv/releases/latest',
      );
      expect(metadata.releaseDescription, 'N/A');
    });
  });
}
