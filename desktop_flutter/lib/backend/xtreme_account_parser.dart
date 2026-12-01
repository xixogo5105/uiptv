import 'account_media_context.dart';
import 'provider_utilities.dart';
import 'xtreme_credentials.dart';

class XtremeAccountParser {
  const XtremeAccountParser({
    required this.findAccount,
    required this.saveAccount,
  });

  final Account? Function(String name) findAccount;
  final void Function(Account account) saveAccount;

  List<Account> parseAndSave(
    String text, {
    required bool groupAccounts,
    required bool replaceExisting,
  }) {
    final parsed = <_ParsedXtreamAccount>[];
    var block = <String>[];
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = _replaceNonPrintable(rawLine).trim();
      if (line.isEmpty) continue;
      if (_urlPattern.hasMatch(line) && block.isNotEmpty) {
        final account = _parseBlock(block);
        if (account != null) parsed.add(account);
        block = [];
      }
      block.add(line);
    }
    if (block.isNotEmpty) {
      final account = _parseBlock(block);
      if (account != null) parsed.add(account);
    }
    if (parsed.isEmpty) return [];
    return groupAccounts ? _saveGrouped(parsed) : _saveIndividual(parsed);
  }

  List<Account> _saveIndividual(List<_ParsedXtreamAccount> parsed) {
    final created = <Account>[];
    final names = <String>{};
    for (final item in parsed) {
      final name = _nextAccountName(item.url, names);
      final account = _buildAccount(name, item.url, [item.credential]);
      saveAccount(account);
      created.add(account);
      names.add(name);
    }
    return created;
  }

  List<Account> _saveGrouped(List<_ParsedXtreamAccount> parsed) {
    final grouped = <String, Account>{};
    for (final item in parsed) {
      final name = _accountNameFromUrl(item.url);
      final account = grouped[name] ?? findAccount(name);
      if (account == null) {
        grouped[name] = _buildAccount(name, item.url, [item.credential]);
      } else {
        _mergeCredential(account, item.credential);
        grouped[name] = account;
      }
    }
    for (final account in grouped.values) {
      saveAccount(account);
    }
    return grouped.values.toList();
  }

  Account _buildAccount(
    String name,
    String url,
    List<XtremeCredential> credentials,
  ) {
    final account = Account(
      accountName: name,
      dbId: null,
      token: null,
      portalUrl: url,
      action: AccountAction.itv,
      cacheEnabled: true,
      providerSettings: {
        'type': 'XTREME_API',
        'username': credentials.first.username,
        'password': credentials.first.password,
      },
    );
    _writeCredentials(account, credentials);
    return account;
  }

  void _mergeCredential(Account account, XtremeCredential credential) {
    final current = _credentials.parse(
      account.providerSettings['xtremeCredentialsJson'] as String? ?? '',
    );
    if (current.isEmpty) {
      final username = account.providerSettings['username'] as String? ?? '';
      final password = account.providerSettings['password'] as String? ?? '';
      if (username.trim().isNotEmpty && password.trim().isNotEmpty) {
        current.add((
          username: username.trim(),
          password: password,
          isDefault: true,
        ));
      }
    }
    final duplicate = current.any(
      (entry) =>
          entry.username == credential.username &&
          entry.password == credential.password,
    );
    if (!duplicate) {
      current.add((
        username: credential.username,
        password: credential.password,
        isDefault: current.isEmpty,
      ));
    }
    _writeCredentials(account, current);
  }

  void _writeCredentials(Account account, List<XtremeCredential> entries) {
    final normalized = _credentials.normalize(
      entries,
      defaultUsername: account.providerSettings['username'] as String?,
    );
    final selected = _credentials.resolveDefault(normalized);
    if (selected != null) {
      account.providerSettings['username'] = selected.username;
      account.providerSettings['password'] = selected.password;
    }
    account.providerSettings['xtremeCredentialsJson'] = _credentials.toJson(
      normalized,
    );
  }

  _ParsedXtreamAccount? _parseBlock(List<String> lines) {
    final joined = lines.join(' ');
    final url = _urlPattern.firstMatch(joined)?.group(1);
    if (url == null) return null;
    final username = _usernamePattern.firstMatch(joined)?.group(2);
    final password = _passwordPattern.firstMatch(joined)?.group(2);
    final tokens = _unlabeledTokens(joined, url, username, password);
    final resolvedUsername =
        username ?? (tokens.isNotEmpty ? tokens.removeAt(0) : null);
    final resolvedPassword =
        password ?? (tokens.isNotEmpty ? tokens.removeAt(0) : null);
    if (resolvedUsername == null || resolvedPassword == null) return null;
    return _ParsedXtreamAccount(url, (
      username: resolvedUsername,
      password: resolvedPassword,
      isDefault: true,
    ));
  }

  List<String> _unlabeledTokens(
    String block,
    String url,
    String? username,
    String? password,
  ) {
    var remaining = block.replaceFirst(url, '');
    if (username != null) {
      remaining = remaining.replaceFirst(
        RegExp(
          r'\b(user|username|u|name|id)\b\s*[:=]?\s*' +
              RegExp.escape(username),
          caseSensitive: false,
        ),
        '',
      );
    }
    if (password != null) {
      remaining = remaining.replaceFirst(
        RegExp(
          r'\b(pass(word)?|p|pw)\b\s*[:=]?\s*' +
              RegExp.escape(password),
          caseSensitive: false,
        ),
        '',
      );
    }
    return remaining
        .trim()
        .split(RegExp(r'\s+'))
        .where((value) => value.isNotEmpty && value.length > 1)
        .toList();
  }

  String _nextAccountName(String url, Set<String> reserved) {
    final base = _accountNameFromUrl(url);
    if (!reserved.contains(base) && findAccount(base) == null) return base;
    for (var suffix = 2; ; suffix++) {
      final candidate = '$base($suffix)';
      if (!reserved.contains(candidate) && findAccount(candidate) == null) {
        return candidate;
      }
    }
  }

  String _accountNameFromUrl(String url) {
    return ProviderUtilities.nameFromUrl(url);
  }

  String _replaceNonPrintable(String value) =>
      ProviderUtilities.replaceNonPrintableCharacters(value);
}

const _credentials = XtremeCredentials();
final _urlPattern = RegExp(r'(https?://[^\s\])>]+)', caseSensitive: false);
final _usernamePattern = RegExp(
  r'\b(user|username|u|name|id)\b\s*[:=]?\s*(\S+)',
  caseSensitive: false,
);
final _passwordPattern = RegExp(
  r'\b(pass(?:word)?|p|pw)\b\s*[:=]?\s*(\S+)',
  caseSensitive: false,
);

class _ParsedXtreamAccount {
  const _ParsedXtreamAccount(this.url, this.credential);

  final String url;
  final XtremeCredential credential;
}
