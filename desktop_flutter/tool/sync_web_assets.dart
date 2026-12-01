import 'dart:io';

Future<void> main() async {
  final repositoryRoot = Directory.current;
  final source = Directory(
    '${repositoryRoot.path}${Platform.pathSeparator}api-server${Platform.pathSeparator}src${Platform.pathSeparator}main${Platform.pathSeparator}resources${Platform.pathSeparator}web',
  );
  final destination = Directory(
    '${repositoryRoot.path}${Platform.pathSeparator}desktop_flutter${Platform.pathSeparator}assets${Platform.pathSeparator}web',
  );
  if (!await source.exists()) {
    stderr.writeln('Web asset source not found: ${source.path}');
    exitCode = 1;
    return;
  }
  await destination.delete(recursive: true).catchError((_) => destination);
  await destination.create(recursive: true);
  var copied = 0;
  await for (final entity in source.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = entity.path.substring(source.path.length + 1);
    final target = File(
      '${destination.path}${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    await target.parent.create(recursive: true);
    await entity.copy(target.path);
    copied++;
  }
  stdout.writeln('Copied $copied web assets into ${destination.path}');
}
