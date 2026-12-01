import 'account_media_context.dart';
import 'provider_utilities.dart';

// Stalker account import helpers share the account model above.

class StalkerAttributeParser {
  const StalkerAttributeParser();

  bool lineContainsKeyword(String line, List<String> keywords) {
    final normalized = _normalizeFullWidth(line).toLowerCase();
    return keywords.any(
      (keyword) =>
          normalized.contains(_normalizeFullWidth(keyword).toLowerCase()),
    );
  }

  String? extractHexValueFromLine(String line) {
    final cleaned = _normalizeFullWidth(line)
        .replaceAll(RegExp(r'[^\x20-\x7e]'), ' ');
    final tokens = cleaned.trim().split(RegExp(r'\s+'));
    for (final token in tokens.reversed) {
      if (RegExp(r'^[0-9a-fA-F]{6,}$').hasMatch(token)) return token;
    }
    return null;
  }
}

class StalkerAccountParser {
  const StalkerAccountParser();

  List<Account> parseAndSave(
    String text, {
    required bool groupAccounts,
    required Account? Function(String name) findAccount,
    required void Function(Account account) saveAccount,
  }) {
    final parsed = <_ParsedStalkerAccount>[];
    var portal = '';
    _ParsedStalkerAccount? current;
    final urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
    final macPattern = RegExp(
      r'(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}',
      caseSensitive: false,
    );
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = _normalizeFullWidth(rawLine).trim();
      if (line.isEmpty) continue;
      final url = urlPattern.firstMatch(line)?.group(0);
      if (url != null) {
        portal = url;
        continue;
      }
      final mac = macPattern.firstMatch(line)?.group(0);
      if (mac != null) {
        if (current != null) parsed.add(current);
        current = _ParsedStalkerAccount(portal: portal, mac: mac);
        continue;
      }
      current?.apply(line);
    }
    if (current != null) parsed.add(current);

    final grouped = <String, _ParsedStalkerAccount>{};
    final individual = <_ParsedStalkerAccount>[];
    for (final account in parsed) {
      if (!groupAccounts) {
        individual.add(account);
        continue;
      }
      final key = [
        account.portal.toLowerCase(),
        account.serialNumber.toLowerCase(),
        account.deviceId1.toLowerCase(),
        account.deviceId2.toLowerCase(),
        account.signature.toLowerCase(),
      ].join('|');
      final existing = grouped[key];
      if (existing == null) {
        grouped[key] = account;
      } else {
        existing.macs.addAll(account.macs);
      }
    }

    final results = <Account>[];
    final nameCounts = <String, int>{};
    for (final parsedAccount in [...individual, ...grouped.values]) {
      final baseName = ProviderUtilities.nameFromUrl(parsedAccount.portal);
      final occurrence = nameCounts.update(
        baseName,
        (value) => value + 1,
        ifAbsent: () => 0,
      );
      final name = occurrence == 0 ? baseName : '$baseName($occurrence)';
      final account = Account(
        accountName: name,
        dbId: null,
        token: null,
        portalUrl: parsedAccount.portal,
        action: AccountAction.itv,
        cacheEnabled: true,
        providerSettings: {
          'type': 'STALKER_PORTAL',
          'macAddress': parsedAccount.macs.first,
          'macAddressList': parsedAccount.macs.join(','),
          if (parsedAccount.serialNumber.isNotEmpty)
            'serialNumber': parsedAccount.serialNumber,
          if (parsedAccount.deviceId1.isNotEmpty)
            'deviceId1': parsedAccount.deviceId1,
          if (parsedAccount.deviceId2.isNotEmpty)
            'deviceId2': parsedAccount.deviceId2,
          if (parsedAccount.signature.isNotEmpty)
            'signature': parsedAccount.signature,
        },
      );
      final existing = findAccount(name);
      if (existing == null) {
        saveAccount(account);
        results.add(account);
      } else {
        final settings = existing.providerSettings;
        final currentMacs =
            (settings['macAddressList'] as String?) ??
            (settings['macAddress'] as String?) ??
            '';
        final additions = parsedAccount.macs.where(
          (mac) => !currentMacs.split(',').contains(mac),
        );
        settings['macAddressList'] = [
          currentMacs,
          ...additions,
        ].where((value) => value.isNotEmpty).join(',');
        for (final entry in account.providerSettings.entries) {
          if (entry.key != 'macAddress' && entry.key != 'macAddressList') {
            settings.putIfAbsent(entry.key, () => entry.value);
          }
        }
        saveAccount(existing);
        results.add(existing);
      }
    }
    return results;
  }
}

String _normalizeFullWidth(String value) => String.fromCharCodes(
  value.runes.map(
    (rune) => rune >= 0xff01 && rune <= 0xff5e ? rune - 0xfee0 : rune,
  ),
);

class _ParsedStalkerAccount {
  _ParsedStalkerAccount({required this.portal, required String mac}) {
    macs.add(mac);
  }

  final String portal;
  final List<String> macs = [];
  String serialNumber = '';
  String deviceId1 = '';
  String deviceId2 = '';
  String signature = '';

  void apply(String line) {
    final lower = line.toLowerCase();
    final serial = RegExp(
      r'(?:sn|serial).*?([a-f0-9]{10,32})\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (serial != null) serialNumber = serial.group(1)!;
    final signatureMatch = RegExp(
      r'(?:signature|signature1|sig).*?([a-f0-9]{64})\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (signatureMatch != null) signature = signatureMatch.group(1)!;
    final device1 = RegExp(
      r'(?:id\s*1|device\s*id\s*1|device\s*1).*?([a-f0-9]{32,64})\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (device1 != null) {
      deviceId1 = device1.group(1)!;
      if (RegExp(r'1\s*/\s*2').hasMatch(lower)) deviceId2 = deviceId1;
    }
    final device2 = RegExp(
      r'(?:id\s*2|device\s*id\s*2|device\s*2).*?([a-f0-9]{10,64})\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (device2 != null) deviceId2 = device2.group(1)!;
  }
}

class StalkerPortalParser {
  const StalkerPortalParser({
    required this.findAccount,
    required this.saveAccount,
  });

  final Account? Function(String name) findAccount;
  final void Function(Account account) saveAccount;

  List<Account> parseAndSave(String text, bool groupAccounts, bool replace) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .where(
          (line) =>
              !(line.contains('http') &&
                  line.contains('?') &&
                  line.contains('=')),
        )
        .map(_normalizeStalkerText);
    final parsed = <_ParsedPortalAccount>[];
    var current = _ParsedPortalAccount();
    String? lastSeenUrl;
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final url = RegExp(
        r'https?://\S+',
        caseSensitive: false,
      ).firstMatch(line)?.group(0);
      final mac = url == null
          ? RegExp(
              r'([0-9a-f]{2}[:-](?:[0-9a-f]{2}[:-]){4}[0-9a-f]{2})',
              caseSensitive: false,
            ).firstMatch(line)?.group(1)
          : null;
      if (url != null) lastSeenUrl = url;
      if (mac != null && current.macAddress != null) {
        if (current.isValid) parsed.add(current);
        current = _ParsedPortalAccount(url: lastSeenUrl);
      }
      applyLineMetadata(current.account, trimmed);
      _applyParsedAttributes(current, line);
    }
    if (current.isValid) parsed.add(current);
    return _saveAccounts(parsed, groupAccounts);
  }

  void appendMacAddress(Account account, String address) {
    final current =
        _setting(account, 'macAddressList') ??
        _setting(account, 'macAddress') ??
        '';
    if (current.isEmpty) {
      account.providerSettings['macAddressList'] = address;
    } else if (!current.contains(address)) {
      account.providerSettings['macAddressList'] = '$current,$address';
    }
  }

  void saveGroupedAccount(
    Account account,
    Map<String, Account> groupedAccounts,
    List<Account> createdAccounts,
    Set<String> processedNames,
  ) {
    final key = _nameFromUrl(account.portalUrl.replaceAll('_', ''));
    final inBatch = groupedAccounts[key];
    if (inBatch != null) {
      appendMacAddress(inBatch, _macAddress(account));
      _mergeExtraParameters(inBatch, account);
      return;
    }
    final existing = _findExisting(account, extraParameters: false);
    if (existing != null) {
      appendMacAddress(existing, _macAddress(account));
      _mergeExtraParameters(existing, account);
      groupedAccounts[key] = existing;
      processedNames.add(existing.accountName);
      return;
    }
    final name = _nextAccountName(account.portalUrl, processedNames);
    account.accountName = name;
    account.providerSettings['macAddressList'] = _macAddress(account);
    groupedAccounts[key] = account;
    processedNames.add(name);
    createdAccounts.add(account);
  }

  void applyLineMetadata(Account account, String line) {
    if (line.toUpperCase() == 'POST') {
      account.providerSettings['httpMethod'] = 'POST';
    }
    final timezone = detectTimezone(line);
    if (timezone != null) account.providerSettings['timezone'] = timezone;
  }

  String? detectTimezone(String line) =>
      RegExp(r'\b[A-Za-z_+-]+/[A-Za-z0-9_+./-]+\b').firstMatch(line)?.group(0);

  List<Account> _saveAccounts(
    List<_ParsedPortalAccount> parsed,
    bool groupAccounts,
  ) {
    final grouped = <String, Account>{};
    final groupedExtra = <String, Account>{};
    final individuals = <Account>[];
    final created = <Account>[];
    final names = <String>{};
    for (final item in parsed.where((value) => value.isValid)) {
      final account = item.account;
      if (!groupAccounts) {
        _saveIndividual(account, individuals, created, names);
      } else if (_hasExtraParameters(account)) {
        final key = _extraIdentity(account);
        final batchMatch = groupedExtra[key];
        if (batchMatch != null) {
          appendMacAddress(batchMatch, _macAddress(account));
          _mergeExtraParameters(batchMatch, account);
          continue;
        }
        final existing = _findExisting(account, extraParameters: true);
        if (existing != null) {
          appendMacAddress(existing, _macAddress(account));
          _mergeExtraParameters(existing, account);
          groupedExtra[key] = existing;
          if (!individuals.contains(existing)) individuals.add(existing);
          names.add(existing.accountName);
          continue;
        }
        _saveIndividual(account, individuals, created, names);
        groupedExtra[key] = account;
      } else {
        saveGroupedAccount(account, grouped, created, names);
      }
    }
    for (final account in individuals) {
      saveAccount(account);
    }
    for (final account in grouped.values) {
      saveAccount(account);
    }
    return [...individuals, ...grouped.values];
  }

  void _saveIndividual(
    Account account,
    List<Account> individuals,
    List<Account> created,
    Set<String> names,
  ) {
    final name = _nextAccountName(account.portalUrl, names);
    account.accountName = name;
    account.providerSettings['macAddressList'] = _macAddress(account);
    individuals.add(account);
    created.add(account);
    names.add(name);
  }

  Account? _findExisting(Account account, {required bool extraParameters}) {
    final base = _nameFromUrl(account.portalUrl.replaceAll('_', ''));
    final candidateNames = <String>[base, '$base(1)', '$base(2)'];
    for (var i = 3; i < 1000; i++) {
      final name = '$base($i)';
      if (findAccount(name) == null) break;
      candidateNames.add(name);
    }
    for (final name in candidateNames) {
      final candidate = findAccount(name);
      if (candidate == null ||
          candidate.providerSettings['type'] != 'STALKER_PORTAL' ||
          _nameFromUrl(candidate.portalUrl.replaceAll('_', '')).toLowerCase() !=
              base.toLowerCase()) {
        continue;
      }
      if (extraParameters
          ? _sameExtraIdentity(candidate, account)
          : !_hasExtraParameters(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  bool _sameExtraIdentity(Account left, Account right) =>
      _normalizeIdentity(_setting(left, 'serialNumber')) ==
          _normalizeIdentity(_setting(right, 'serialNumber')) &&
      _normalizeIdentity(_setting(left, 'deviceId1')) ==
          _normalizeIdentity(_setting(right, 'deviceId1')) &&
      _normalizeIdentity(_setting(left, 'deviceId2')) ==
          _normalizeIdentity(_setting(right, 'deviceId2')) &&
      _normalizeIdentity(_setting(left, 'signature')) ==
          _normalizeIdentity(_setting(right, 'signature'));

  bool _hasExtraParameters(Account account) => [
    'serialNumber',
    'deviceId1',
    'deviceId2',
    'signature',
  ].any((key) => (_setting(account, key) ?? '').trim().isNotEmpty);

  String _extraIdentity(Account account) => [
    _nameFromUrl(account.portalUrl.replaceAll('_', '')).toLowerCase(),
    for (final key in ['serialNumber', 'deviceId1', 'deviceId2', 'signature'])
      _normalizeIdentity(_setting(account, key)),
  ].join('|');

  void _mergeExtraParameters(Account target, Account source) {
    for (final key in [
      'serialNumber',
      'deviceId1',
      'deviceId2',
      'signature',
      'timezone',
      'httpMethod',
    ]) {
      final current = _setting(target, key);
      final incoming = _setting(source, key);
      if ((current == null || current.trim().isEmpty) &&
          incoming != null &&
          incoming.trim().isNotEmpty) {
        target.providerSettings[key] = incoming;
      }
    }
  }

  String _nextAccountName(String url, Set<String> reservedNames) {
    final base = _nameFromUrl(url);
    if (!reservedNames.contains(base) && findAccount(base) == null) return base;
    for (var suffix = 2; ; suffix++) {
      final name = '$base($suffix)';
      if (!reservedNames.contains(name) && findAccount(name) == null) {
        return name;
      }
    }
  }

  String _nameFromUrl(String url) {
    return ProviderUtilities.nameFromUrl(url);
  }

  String? _setting(Account account, String key) =>
      account.providerSettings[key] as String?;

  String _normalizeIdentity(String? value) => value?.trim().toLowerCase() ?? '';

  String _macAddress(Account account) => _setting(account, 'macAddress') ?? '';

  void _applyParsedAttributes(_ParsedPortalAccount parsed, String line) {
    final account = parsed.account;
    final url = RegExp(
      r'https?://\S+',
      caseSensitive: false,
    ).firstMatch(line)?.group(0);
    if (url != null && account.portalUrl.isEmpty) {
      account.portalUrl = url;
      account.providerSettings['type'] = 'STALKER_PORTAL';
    }
    final mac = RegExp(
      r'([0-9a-f]{2}[:-](?:[0-9a-f]{2}[:-]){4}[0-9a-f]{2})',
      caseSensitive: false,
    ).firstMatch(line)?.group(1);
    if (mac != null) account.providerSettings['macAddress'] = mac;

    if (RegExp(r'(?:sn|serial)\s*cut', caseSensitive: false).hasMatch(line)) {
      final cut = RegExp(
        r'[a-f0-9]{13,16}',
        caseSensitive: false,
      ).firstMatch(line)?.group(0);
      if (cut != null) {
        account.providerSettings['serialNumber'] = cut.toUpperCase();
      }
    } else {
      final serial = RegExp(
        r'(?:sn|serial).*?([a-f0-9]{10,32})\b',
        caseSensitive: false,
      ).firstMatch(line)?.group(1);
      if (serial != null && _setting(account, 'serialNumber') == null) {
        account.providerSettings['serialNumber'] = serial;
      }
    }
    final signature = RegExp(
      r'(?:signature|signature1|sig).*?([a-f0-9]{64})\b',
      caseSensitive: false,
    ).firstMatch(line)?.group(1);
    if (signature != null && _setting(account, 'signature') == null) {
      account.providerSettings['signature'] = signature;
    }
    final genericDeviceId = RegExp(
      r'(?:device\s*id(?![\s\d])|\bdevice\b(?![\s\d])|\bid\b(?![\s\d])).*?([a-f0-9]{10,64})\b',
      caseSensitive: false,
    ).firstMatch(line)?.group(1);
    if (genericDeviceId != null) {
      account.providerSettings['deviceId1'] = genericDeviceId;
      account.providerSettings['deviceId2'] = genericDeviceId;
    }
    final device1 = RegExp(
      r'(?:id\s*1|device\s*id\s*1|device\s*1).*?([a-f0-9]{32,64})\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (device1 != null) {
      account.providerSettings['deviceId1'] = device1.group(1);
      if (RegExp(r'1\s*/\s*2').hasMatch(line)) {
        account.providerSettings['deviceId2'] = device1.group(1);
      }
    }
    final device2 = RegExp(
      r'(?:id\s*2|device\s*id\s*2|device\s*2).*?([a-f0-9]{10,64})\b',
      caseSensitive: false,
    ).firstMatch(line)?.group(1);
    if (device2 != null) account.providerSettings['deviceId2'] = device2;
  }
}

String _normalizeStalkerText(String value) =>
    ProviderUtilities.sanitizeStalkerText(value);

class _ParsedPortalAccount {
  _ParsedPortalAccount({String? url})
    : account = Account(
        accountName: '',
        dbId: null,
        token: null,
        portalUrl: url ?? '',
        action: AccountAction.itv,
        cacheEnabled: true,
        providerSettings: {'type': 'STALKER_PORTAL'},
      );

  final Account account;
  String? get macAddress => account.providerSettings['macAddress'] as String?;
  bool get isValid =>
      account.portalUrl.isNotEmpty && macAddress?.isNotEmpty == true;
}
