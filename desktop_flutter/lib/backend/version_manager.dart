typedef DesktopVersionMetadata = ({String version, String releaseDescription});

class DesktopVersionManager {
  const DesktopVersionManager._();

  static const releaseUrl =
      'https://github.com/xixogo5105/uiptv/releases/latest';
  static const releaseDescription = 'N/A';
  static const _compiledVersion = String.fromEnvironment(
    'UIPTV_VERSION',
    defaultValue: '1.0.0',
  );

  static String getCurrentVersion() => resolveVersion([_compiledVersion]);

  static String resolveVersion(List<String?> candidates) {
    for (final candidate in candidates) {
      if (isResolvedVersionValue(candidate)) return candidate!.trim();
    }
    return 'N/A';
  }

  static bool isResolvedVersionValue(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    return trimmed.isNotEmpty &&
        trimmed.toLowerCase() != 'n/a' &&
        !trimmed.contains(r'${');
  }

  static DesktopVersionMetadata resolveMetadata({
    required String? resourceVersion,
    required String? packageVersion,
    required String? mavenVersion,
    required String? localProjectVersion,
    required String? releaseDescription,
  }) => (
    version: resolveVersion([
      resourceVersion,
      packageVersion,
      mavenVersion,
      localProjectVersion,
    ]),
    releaseDescription: isResolvedVersionValue(releaseDescription)
        ? releaseDescription!.trim()
        : 'N/A',
  );
}
