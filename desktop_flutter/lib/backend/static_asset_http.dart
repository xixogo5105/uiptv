import 'dart:io';
import 'dart:typed_data';

enum StaticAssetServerKind { css, javascript, manifest, image, spaHtml, icon }

typedef StaticAssetResponse = ({
  int statusCode,
  String? contentType,
  String? allow,
  List<int> body,
});

class StaticAssetHttpServer {
  const StaticAssetHttpServer({
    this.webRootPath,
    this.readBundledAsset,
    this.assetPrefix = 'assets/web',
  });

  const StaticAssetHttpServer.bundled({
    required Future<ByteData> Function(String assetPath) readAsset,
    this.assetPrefix = 'assets/web',
  }) : readBundledAsset = readAsset,
       webRootPath = null;

  final String Function()? webRootPath;

  /// Optional Flutter asset-bundle reader used by packaged desktop builds.
  /// The path passed to it is relative to [assetPrefix].
  final Future<ByteData> Function(String assetPath)? readBundledAsset;
  final String assetPrefix;

  Future<StaticAssetResponse> handle({
    required StaticAssetServerKind server,
    required String requestPath,
    required String method,
  }) async {
    final verb = method.toUpperCase();
    if ({
          StaticAssetServerKind.css,
          StaticAssetServerKind.image,
          StaticAssetServerKind.icon,
        }.contains(server) &&
        verb != 'GET') {
      return _response(405, allow: 'GET');
    }

    final uri = Uri.tryParse(requestPath);
    if (uri == null) return _response(404);
    final path = uri.path;
    String? contentType;
    switch (server) {
      case StaticAssetServerKind.css:
        contentType = fontContentTypeFor(path) ?? 'text/css; charset=utf-8';
      case StaticAssetServerKind.javascript:
        contentType = 'text/javascript; charset=utf-8';
      case StaticAssetServerKind.manifest:
        contentType = 'application/json; charset=utf-8';
      case StaticAssetServerKind.image:
        contentType = imageContentType(path);
      case StaticAssetServerKind.spaHtml:
        contentType = 'text/html; charset=utf-8';
      case StaticAssetServerKind.icon:
        contentType = _iconContentType(path);
    }
    if (contentType == null) return _response(404);

    final relativePath = _resolveRelativePath(path);
    if (relativePath == null) return _response(404);
    if (readBundledAsset case final readAsset?) {
      try {
        final data = await readAsset('$assetPrefix/$relativePath');
        return _response(
          200,
          contentType: contentType,
          body: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } on Object {
        return _response(404);
      }
    }
    final filePath = await _resolveFile(relativePath);
    if (filePath == null) return _response(404);
    try {
      return _response(
        200,
        contentType: contentType,
        body: await File(filePath).readAsBytes(),
      );
    } on FileSystemException {
      return _response(404);
    }
  }

  static String? imageContentType(String? path) {
    if (path == null) return null;
    final lower = path.toLowerCase();
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.ico')) return 'image/x-icon';
    return null;
  }

  static String? fontContentTypeFor(String? path) {
    if (path == null) return null;
    final lower = path.toLowerCase();
    if (lower.endsWith('.woff2')) return 'font/woff2';
    if (lower.endsWith('.woff')) return 'font/woff';
    return null;
  }

  static String? sanitizeClasspathPath(String? path) {
    if (path == null || path.isEmpty) return null;
    final normalized = path.replaceAll('\\', '/');
    if (normalized.contains('..') ||
        normalized.startsWith('/') ||
        normalized.contains('//')) {
      return null;
    }
    final segments = normalized.split('/');
    if (segments.any(
      (segment) =>
          segment.isEmpty || !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(segment),
    )) {
      return null;
    }
    return normalized;
  }

  String? _resolveRelativePath(String requestPath) {
    if (requestPath.isEmpty || !requestPath.startsWith('/')) return null;
    final relative = requestPath.substring(1).replaceAll('\\', '/');
    if (relative.isEmpty) return null;
    final segments = relative.split('/');
    if (segments.any(
      (segment) => segment.isEmpty || segment == '.' || segment == '..',
    )) {
      return null;
    }
    return relative;
  }

  Future<String?> _resolveFile(String relative) async {
    final rootPath = webRootPath;
    if (rootPath == null) return null;
    try {
      final rootDirectory = Directory(rootPath()).absolute;
      final root = await rootDirectory.resolveSymbolicLinks();
      final target = File(
        '${rootDirectory.path}${Platform.pathSeparator}${relative.split('/').join(Platform.pathSeparator)}',
      );
      final resolved = await target.resolveSymbolicLinks();
      if (!resolved.startsWith('$root${Platform.pathSeparator}') ||
          !await File(resolved).exists()) {
        return null;
      }
      return resolved;
    } on FileSystemException {
      return null;
    }
  }

  static String? _iconContentType(String path) => switch (path) {
    '/icon.ico' => 'image/x-icon',
    '/icon.png' ||
    '/icon-192.png' ||
    '/icon-512.png' ||
    '/icon-maskable-512.png' => 'image/png',
    _ => null,
  };

  static StaticAssetResponse _response(
    int statusCode, {
    String? contentType,
    String? allow,
    List<int> body = const [],
  }) => (
    statusCode: statusCode,
    contentType: contentType,
    allow: allow,
    body: body,
  );
}
