class PlatformUtilities {
  const PlatformUtilities();

  String userHomeDirectory(
    String homeDirectory, {
    required bool isWindowsOrMacOs,
  }) {
    final root = homeDirectory.trim().replaceFirst(RegExp(r'[\\/]+$'), '');
    final suffix = isWindowsOrMacOs ? 'uiptv' : '.config/uiptv';
    if (root.isEmpty) return suffix;
    final separator = root.contains('\\') && !root.contains('/') ? '\\' : '/';
    return '$root$separator${suffix.replaceAll('/', separator)}';
  }

  String webServerRootDirectory(
    String workingDirectory, {
    required bool Function(String path) directoryExists,
  }) {
    final candidates = [
      _join(workingDirectory, ['web']),
      _join(workingDirectory, ['src', 'main', 'resources', 'web']),
      _join(workingDirectory, ['target', 'classes', 'web']),
      _join(workingDirectory, ['api-server', 'src', 'main', 'resources', 'web']),
      _join(workingDirectory, ['api-server', 'target', 'classes', 'web']),
      _join(workingDirectory, ['server', 'src', 'main', 'resources', 'web']),
      _join(workingDirectory, ['server', 'web']),
    ];
    for (final candidate in candidates) {
      if (directoryExists(candidate)) return candidate;
    }
    return candidates[1];
  }

  void executeCommand(
    String command,
    String arguments, {
    required void Function(List<String> command) run,
  }) {
    try {
      run([command, arguments]);
    } catch (_) {
      // Java logs launch errors and returns without interrupting the caller.
    }
  }

  String _join(String root, List<String> segments) {
    final cleanRoot = root.replaceFirst(RegExp(r'[\\/]+$'), '');
    final separator = cleanRoot.contains('\\') && !cleanRoot.contains('/')
        ? '\\'
        : '/';
    return [cleanRoot, ...segments].where((part) => part.isNotEmpty).join(separator);
  }
}
