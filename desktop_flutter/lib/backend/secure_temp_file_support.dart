import 'dart:io';
import 'dart:math';

class OwnerOnlyAclEntry {
  OwnerOnlyAclEntry({
    required this.principal,
    required this.allow,
    required Set<String> permissions,
    Set<String> flags = const {},
  }) : permissions = Set.unmodifiable(permissions),
       flags = Set.unmodifiable(flags);

  final String principal;
  final bool allow;
  final Set<String> permissions;
  final Set<String> flags;
}

abstract interface class OwnerOnlyAclView {
  String get owner;
  List<OwnerOnlyAclEntry> getAcl();
  void setAcl(List<OwnerOnlyAclEntry> entries);
}

/// Creates and secures per-user temporary files used for database transfers.
class SecureTempFileSupport {
  SecureTempFileSupport({Directory? applicationTempDirectory})
    : applicationTempDirectory =
          (applicationTempDirectory ?? _defaultApplicationTempDirectory())
              .absolute;

  final Directory applicationTempDirectory;
  final Random _random = Random.secure();

  static Directory _defaultApplicationTempDirectory() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return Directory(_join(_join(home, '.uiptv'), 'tmp'));
  }

  File createTempFile(String prefix, String suffix) {
    _validateFilenamePart(prefix, 'prefix');
    _validateFilenamePart(suffix, 'suffix');
    ensureApplicationTempDirectory();
    for (var attempt = 0; attempt < 100; attempt++) {
      final name = '$prefix${_random.nextInt(1 << 32).toRadixString(16)}$suffix';
      final file = File(_join(applicationTempDirectory.path, name));
      try {
        file.createSync(exclusive: true);
      } on FileSystemException {
        if (file.existsSync()) continue;
        rethrow;
      }
      try {
        ensureOwnerOnlyFileAccess(file);
      } on Object {
        file.deleteSync();
        rethrow;
      }
      return file;
    }
    throw FileSystemException(
      'Unable to allocate a unique temporary file',
      applicationTempDirectory.path,
    );
  }

  Directory createTempDirectory(String prefix) {
    _validateFilenamePart(prefix, 'prefix');
    ensureApplicationTempDirectory();
    final directory = applicationTempDirectory.createTempSync(prefix);
    try {
      ensureOwnerOnlyDirectoryAccess(directory);
      return directory;
    } on Object {
      directory.deleteSync(recursive: true);
      rethrow;
    }
  }

  void ensureApplicationTempDirectory() {
    if (File(applicationTempDirectory.path).existsSync()) {
      throw FileSystemException(
        'Application temp path is a file, not a directory',
        applicationTempDirectory.path,
      );
    }
    applicationTempDirectory.createSync(recursive: true);
    ensureOwnerOnlyDirectoryAccess(applicationTempDirectory);
  }

  void ensureOwnerOnlyDirectoryAccess(Directory directory) {
    ensureBestEffortOwnerOnlyDirectoryAccess(directory);
  }

  void ensureOwnerOnlyFileAccess(File file) {
    ensureBestEffortOwnerOnlyFileAccess(file);
  }

  void ensureBestEffortOwnerOnlyDirectoryAccess(FileSystemEntity path) {
    if (path is! Directory || !path.existsSync()) {
      throw FileSystemException('Unable to prepare temp directory', path.path);
    }
    _restrictAccess(path.path, directory: true);
  }

  void ensureBestEffortOwnerOnlyFileAccess(FileSystemEntity path) {
    if (path is! File || !path.existsSync()) {
      throw FileSystemException('Unable to prepare temp file', path.path);
    }
    _restrictAccess(path.path, directory: false);
  }

  static void ensureOwnerOnlyAcl(OwnerOnlyAclView? view, {required bool directory}) {
    if (view == null) {
      throw FileSystemException(
        'Owner-only temp access requires ACL support',
      );
    }
    final expected = [
      OwnerOnlyAclEntry(
        principal: view.owner,
        allow: true,
        permissions: const {
          'readData',
          'writeData',
          'appendData',
          'readNamedAttributes',
          'writeNamedAttributes',
          'execute',
          'deleteChild',
          'readAttributes',
          'writeAttributes',
          'delete',
          'readAcl',
          'writeAcl',
          'writeOwner',
          'synchronize',
        },
        flags: directory ? const {'directoryInherit', 'fileInherit'} : const {},
      ),
    ];
    view.setAcl(expected);
    if (!_sameAcl(view.getAcl(), expected)) {
      throw FileSystemException('Unable to verify owner-only temp access');
    }
  }

  static void _restrictAccess(String path, {required bool directory}) {
    if (Platform.isWindows) {
      _restrictWindowsAcl(path, directory: directory);
    } else {
      final result = Process.runSync('chmod', [directory ? '700' : '600', path]);
      if (result.exitCode != 0) {
        throw FileSystemException(
          'Unable to restrict temporary path permissions: ${result.stderr}',
          path,
        );
      }
      final actual = FileStat.statSync(path).mode & 0x1ff;
      final expected = directory ? 0x1c0 : 0x180;
      if (actual != expected) {
        throw FileSystemException(
          'Unable to verify owner-only temporary path permissions',
          path,
        );
      }
    }
  }

  static void _restrictWindowsAcl(String path, {required bool directory}) {
    const script = r'''
$target = [Environment]::GetEnvironmentVariable('UIPTV_SECURE_TEMP_PATH')
$isDirectory = [Environment]::GetEnvironmentVariable('UIPTV_SECURE_TEMP_DIRECTORY') -eq 'true'
try {
  $acl = Get-Acl -LiteralPath $target -ErrorAction Stop
  $acl.SetAccessRuleProtection($true, $false)
  foreach ($entry in @($acl.Access)) { [void]$acl.RemoveAccessRuleSpecific($entry) }
  $owner = $acl.GetOwner([System.Security.Principal.NTAccount])
  $inheritance = if ($isDirectory) {
    [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
      [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
  } else { [System.Security.AccessControl.InheritanceFlags]::None }
  $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
    $owner,
    [System.Security.AccessControl.FileSystemRights]::FullControl,
    $inheritance,
    [System.Security.AccessControl.PropagationFlags]::None,
    [System.Security.AccessControl.AccessControlType]::Allow)
  $acl.SetAccessRule($rule)
  Set-Acl -LiteralPath $target -AclObject $acl -ErrorAction Stop
  $verifiedAcl = Get-Acl -LiteralPath $target -ErrorAction Stop
  $entries = @($verifiedAcl.Access)
  $expectedInheritance = if ($isDirectory) { $inheritance } else {
    [System.Security.AccessControl.InheritanceFlags]::None
  }
  if ($entries.Count -ne 1 -or
      $entries[0].IdentityReference -ne $owner -or
      $entries[0].AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow -or
      $entries[0].FileSystemRights -ne [System.Security.AccessControl.FileSystemRights]::FullControl -or
      $entries[0].InheritanceFlags -ne $expectedInheritance) { exit 1 }
} catch {
  Write-Error $_
  exit 1
}
''';
    final result = Process.runSync(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-Command', script],
      environment: {
        'UIPTV_SECURE_TEMP_PATH': path,
        'UIPTV_SECURE_TEMP_DIRECTORY': directory ? 'true' : 'false',
      },
      includeParentEnvironment: true,
    );
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to restrict temporary path ACL: ${result.stderr}',
        path,
      );
    }
  }

  static bool _sameAcl(
    List<OwnerOnlyAclEntry> actual,
    List<OwnerOnlyAclEntry> expected,
  ) {
    if (actual.length != expected.length) return false;
    for (var index = 0; index < actual.length; index++) {
      final left = actual[index];
      final right = expected[index];
      if (left.principal != right.principal ||
          left.allow != right.allow ||
          !_sameSet(left.permissions, right.permissions) ||
          !_sameSet(left.flags, right.flags)) {
        return false;
      }
    }
    return true;
  }

  static bool _sameSet(Set<String> left, Set<String> right) =>
      left.length == right.length && left.containsAll(right);

  static void _validateFilenamePart(String value, String label) {
    if (value.isEmpty || value.contains('/') || value.contains(r'\')) {
      throw ArgumentError.value(value, label, 'must be a non-empty filename part');
    }
  }

  static String _join(String parent, String child) =>
      parent.endsWith(Platform.pathSeparator)
      ? '$parent$child'
      : '$parent${Platform.pathSeparator}$child';
}
