import 'dart:io';

class WebFileResolveException implements Exception {
  const WebFileResolveException(this.message);

  final String message;

  @override
  String toString() => message;
}

class WebFileResolver {
  const WebFileResolver({required this.webRootPath});

  final String Function() webRootPath;

  Future<File> resolve(String? requestPath) async {
    if (requestPath == null || requestPath.trim().isEmpty) {
      throw const WebFileResolveException('Invalid path');
    }
    // Validate the caller's path before Uri normalizes dot segments. Checking
    // only uri.path would turn `/../secret` into `/secret` and hide traversal.
    final rawPath = requestPath.split('?').first.split('#').first;
    final decodedRawPath = Uri.decodeComponent(rawPath).replaceAll('\\', '/');
    if (decodedRawPath.split('/').any((segment) => segment == '..')) {
      throw const WebFileResolveException('Invalid path');
    }
    final uri = Uri.tryParse(requestPath);
    final path = uri?.path;
    if (path == null || path.isEmpty || !path.startsWith('/')) {
      throw const WebFileResolveException('Invalid path');
    }
    final relative = path.substring(1).replaceAll('\\', '/');
    if (relative.isEmpty) throw const WebFileResolveException('Invalid path');

    try {
      final rootDirectory = Directory(webRootPath()).absolute;
      final rootReal = await rootDirectory.resolveSymbolicLinks();
      final candidate = File(
        '${rootDirectory.path}${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
      );
      final resolvedPath = await candidate.resolveSymbolicLinks();
      final rootPrefix = rootReal.endsWith(Platform.pathSeparator)
          ? rootReal
          : '$rootReal${Platform.pathSeparator}';
      final resolved = File(resolvedPath);
      if (!resolvedPath.startsWith(rootPrefix) ||
          await FileSystemEntity.type(resolvedPath) !=
              FileSystemEntityType.file) {
        throw const WebFileResolveException('File not found');
      }
      return resolved;
    } on WebFileResolveException {
      rethrow;
    } on FileSystemException {
      throw const WebFileResolveException('File not found');
    }
  }

  Future<String> readUtf8(File file) async {
    try {
      return await file.readAsString();
    } on FileSystemException catch (error) {
      throw WebFileResolveException(
        'Unable to read web file: ${error.message}',
      );
    }
  }
}
