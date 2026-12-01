import 'dart:io';

typedef M3uAccountCandidate = ({
  String accountName,
  String type,
  String url,
  String m3u8Path,
  String? username,
  String? password,
  List<M3uAccountCredential> credentials,
});

class M3uAccountCredential {
  const M3uAccountCredential({required this.username, required this.password});

  final String username;
  final String password;
}

/// The parsing stage of bulk M3U account import.
class M3uAccountParser {
  const M3uAccountParser();

  List<M3uAccountCandidate> parse(
    String text, {
    required bool convertM3uToXtreme,
    bool groupConvertedXtremeAccounts = false,
  }) {
    final parsed = <_ParsedM3uAccount>[];
    for (final rawLine in text.split(RegExp(r'\r?\n|\r'))) {
      final cleaned = rawLine.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');
      for (final token in cleaned.split(RegExp(r'\s+'))) {
        final uri = Uri.tryParse(token.trim());
        if (uri == null ||
            (uri.scheme.toLowerCase() != 'http' &&
                uri.scheme.toLowerCase() != 'https') ||
            uri.host.isEmpty) {
          continue;
        }
        final query = uri.queryParameters;
        final username = query['username'];
        final password = query['password'];
        final converted =
            convertM3uToXtreme &&
            uri.path.toLowerCase().endsWith('/get.php') &&
            (uri.hasQuery) &&
            username != null &&
            username.isNotEmpty &&
            password != null &&
            password.isNotEmpty;
        final endpoint = converted
            ? token.substring(0, token.toLowerCase().indexOf('get.php?'))
            : token;
        parsed.add(
          _ParsedM3uAccount(
            accountName: _urlName(endpoint),
            type: converted ? 'XTREME_API' : 'M3U8_URL',
            url: endpoint,
            m3u8Path: converted ? '' : token,
            username: converted ? username : null,
            password: converted ? password : null,
            credentials: converted
                ? [M3uAccountCredential(username: username, password: password)]
                : const [],
          ),
        );
      }
    }
    return _allocateNames(
      parsed,
      groupConvertedXtremeAccounts: groupConvertedXtremeAccounts,
    );
  }

  Future<List<M3uAccountCandidate>> importSources(
    List<String> sources, {
    required bool convertM3uToXtreme,
    bool groupConvertedXtremeAccounts = false,
  }) async {
    final parsed = <_ParsedM3uAccount>[];
    for (final source in sources) {
      final local = await _localPlaylist(source);
      if (local != null) {
        parsed.add(local);
        continue;
      }
      parsed.addAll(
        parse(source, convertM3uToXtreme: convertM3uToXtreme).map(
          (account) => _ParsedM3uAccount(
            accountName: account.accountName,
            type: account.type,
            url: account.url,
            m3u8Path: account.m3u8Path,
            username: account.username,
            password: account.password,
            credentials: account.credentials,
          ),
        ),
      );
    }
    return _allocateNames(
      parsed,
      groupConvertedXtremeAccounts: groupConvertedXtremeAccounts,
    );
  }

  Future<_ParsedM3uAccount?> _localPlaylist(String source) async {
    final trimmed = source.trim();
    final uri = Uri.tryParse(trimmed);
    File file;
    if (uri?.scheme.toLowerCase() == 'file') {
      try {
        file = File.fromUri(uri!);
      } on ArgumentError {
        return null;
      }
    } else {
      file = File(trimmed);
    }
    final lowerName = file.uri.pathSegments.isEmpty
        ? ''
        : file.uri.pathSegments.last.toLowerCase();
    if (!lowerName.endsWith('.m3u') && !lowerName.endsWith('.m3u8')) {
      return null;
    }
    if (!await file.exists()) return null;
    final path = file.absolute.path;
    return _ParsedM3uAccount(
      accountName: lowerName,
      type: 'M3U8_LOCAL',
      url: '',
      m3u8Path: path,
    );
  }

  List<M3uAccountCandidate> _allocateNames(
    List<_ParsedM3uAccount> parsed, {
    required bool groupConvertedXtremeAccounts,
  }) {
    final grouped = <String, _ParsedM3uAccount>{};
    final individual = <_ParsedM3uAccount>[];
    for (final item in parsed) {
      if (item.type != 'XTREME_API' || !groupConvertedXtremeAccounts) {
        individual.add(item);
        continue;
      }
      final existing = grouped[item.url];
      if (existing == null) {
        grouped[item.url] = item;
      } else if (item.username != null && item.password != null) {
        final pair = M3uAccountCredential(
          username: item.username!,
          password: item.password!,
        );
        if (!existing.credentials.any(
          (row) =>
              row.username == pair.username && row.password == pair.password,
        )) {
          existing.credentials.add(pair);
        }
      }
    }

    final usedNames = <String>{};
    final accounts = <M3uAccountCandidate>[];
    for (final item in [...individual, ...grouped.values]) {
      var name = item.accountName;
      if (usedNames.contains(name)) {
        var suffix = 2;
        while (usedNames.contains('$name($suffix)')) {
          suffix++;
        }
        name = '$name($suffix)';
      }
      usedNames.add(name);
      final credentials = item.credentials.isNotEmpty
          ? item.credentials
          : item.username != null && item.password != null
          ? [
              M3uAccountCredential(
                username: item.username!,
                password: item.password!,
              ),
            ]
          : const <M3uAccountCredential>[];
      accounts.add((
        accountName: name,
        type: item.type,
        url: item.url,
        m3u8Path: item.m3u8Path,
        username: item.username,
        password: item.password,
        credentials: List.unmodifiable(credentials),
      ));
    }
    return List.unmodifiable(accounts);
  }
}

class _ParsedM3uAccount {
  _ParsedM3uAccount({
    required this.accountName,
    required this.type,
    required this.url,
    required this.m3u8Path,
    this.username,
    this.password,
    List<M3uAccountCredential> credentials = const [],
  }) : credentials = List.of(credentials);

  final String accountName;
  final String type;
  final String url;
  final String m3u8Path;
  final String? username;
  final String? password;
  final List<M3uAccountCredential> credentials;
}

String _urlName(String url) {
  final uri = Uri.tryParse(url);
  if (uri?.host.isNotEmpty == true) return uri!.host;
  if (uri?.pathSegments.isNotEmpty == true) return uri!.pathSegments.last;
  return url;
}
