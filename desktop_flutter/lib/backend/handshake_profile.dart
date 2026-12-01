import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

enum HandshakeAccountStatus { active, suspended }

const _passwordHashPrefix = 'pbkdf2_sha256';
const _passwordHashIterations = 120000;
const _passwordSaltLength = 16;
const _passwordHashLength = 32;

class HandshakeAccountInfo {
  String? expireDate;
  String? accountBalance;
  HandshakeAccountStatus? accountStatus;
  String? tariffName;
  String? tariffPlan;
  String? defaultTimezone;
  String? preferredStbType;
  String? allowedStbTypesJson;
  String? allowedStbTypesForLocalRecordingJson;
  String? passHash;
  String? parentPasswordHash;
  String? passwordHash;
  String? settingsPasswordHash;
  String? accountPagePasswordHash;
  String? profileJson;
}

class HandshakeProfileReader {
  const HandshakeProfileReader();

  String parseJasonToken(String json) {
    try {
      final root = jsonDecode(json);
      if (root is! Map || root['js'] is! Map) return '';
      final token = _string((root['js'] as Map)['token']);
      return token.trim().isEmpty ? '' : token;
    } on FormatException {
      return '';
    }
  }

  HandshakeAccountStatus deriveAccountStatus(Map<String, Object?> json) =>
      isTruthy(json['blocked']?.toString())
      ? HandshakeAccountStatus.suspended
      : HandshakeAccountStatus.active;

  String? deriveExpiryDate(Map<String, Object?> json) {
    final tariffExpiry = _normalizeExpiry(_string(json['tariff_expired_date']));
    if (tariffExpiry.isNotEmpty) return tariffExpiry;
    final billingExpiry = _normalizeExpiry(_string(json['expire_billing_date']));
    if (billingExpiry.isNotEmpty) return billingExpiry;
    final extended = resolveExtendAt(_string(json['extend_at']));
    return extended.isEmpty ? '' : extended;
  }

  String normalizeAccountInfoExpiry(String? value) {
    final normalized = _normalizeExpiry(value ?? '');
    if (normalized.isEmpty) return '';

    final yearFirst = RegExp(
      r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(normalized);
    if (yearFirst != null) {
      return _canonicalDate(
        _makeDate(
          int.parse(yearFirst.group(1)!),
          int.parse(yearFirst.group(2)!),
          int.parse(yearFirst.group(3)!),
          _intOr(yearFirst.group(4), 0),
          _intOr(yearFirst.group(5), 0),
          _intOr(yearFirst.group(6), 0),
        ),
      );
    }

    final yearLast = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(normalized);
    if (yearLast != null) {
      final first = int.parse(yearLast.group(1)!);
      final second = int.parse(yearLast.group(2)!);
      final month = first <= 12 ? first : second;
      final day = first <= 12 ? second : first;
      return _canonicalDate(
        _makeDate(
          int.parse(yearLast.group(3)!),
          month,
          day,
          _intOr(yearLast.group(4), 0),
          _intOr(yearLast.group(5), 0),
          _intOr(yearLast.group(6), 0),
        ),
      );
    }

    final named = RegExp(
      r'^([A-Za-z]+)\s+(\d{1,2}),\s*(\d{4}),\s*(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (named == null) return '';
    const months = {
      'jan': 1,
      'january': 1,
      'feb': 2,
      'february': 2,
      'mar': 3,
      'march': 3,
      'apr': 4,
      'april': 4,
      'may': 5,
      'jun': 6,
      'june': 6,
      'jul': 7,
      'july': 7,
      'aug': 8,
      'august': 8,
      'sep': 9,
      'september': 9,
      'oct': 10,
      'october': 10,
      'nov': 11,
      'november': 11,
      'dec': 12,
      'december': 12,
    };
    final hour12 = int.parse(named.group(4)!);
    final hour = (hour12 % 12) +
        (named.group(6)!.toUpperCase() == 'PM' ? 12 : 0);
    return _canonicalDate(
      _makeDate(
        int.parse(named.group(3)!),
        months[named.group(1)!.toLowerCase()] ?? 0,
        int.parse(named.group(2)!),
        hour,
        int.parse(named.group(5)!),
        0,
      ),
    );
  }

  String resolveExtendAt(String? value) {
    final seconds = int.tryParse(value?.trim() ?? '');
    if (seconds == null || seconds <= 0) return '';
    return _formatDateTime(
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
    );
  }

  bool isTruthy(String? value) {
    final normalized = value?.trim().toLowerCase();
    return normalized == '1' || normalized == 'true' || normalized == 'yes';
  }

  String selectPreferredStbType(String? value) {
    final types = _decodeStringArray(value);
    if (types.isEmpty || allowedContainsMag250(value)) return '';
    return types.first.trim();
  }

  bool allowedContainsMag250(String? value) => _decodeStringArray(value)
      .any((type) => type.trim().toLowerCase() == 'mag250');

  String firstAllowedStbType(String? value, String fallback) {
    final types = _decodeStringArray(value);
    if (types.isEmpty || types.first.trim().isEmpty) return fallback;
    return types.first;
  }

  String normalizeArray(List<Object?> values) =>
      values.isEmpty ? '' : jsonEncode(values);

  String firstNonBlank(List<String>? values) {
    if (values == null) return '';
    for (final value in values) {
      if (value.trim().isNotEmpty) return value;
    }
    return '';
  }

  String hashPassword(String raw) {
    if (raw.trim().isEmpty) return '';
    final random = Random.secure();
    final salt = List<int>.generate(
      _passwordSaltLength,
      (_) => random.nextInt(256),
    );
    final hash = _pbkdf2(
      utf8.encode(raw),
      salt,
      _passwordHashIterations,
      _passwordHashLength,
    );
    return '$_passwordHashPrefix\$$_passwordHashIterations\$'
        '${base64Encode(salt)}\$${base64Encode(hash)}';
  }

  bool slowEquals(List<int>? left, List<int>? right) {
    if (left == null || right == null) return false;
    var difference = left.length ^ right.length;
    final maxLength = max(left.length, right.length);
    for (var index = 0; index < maxLength; index++) {
      final a = index < left.length ? left[index] : 0;
      final b = index < right.length ? right[index] : 0;
      difference |= a ^ b;
    }
    return difference == 0;
  }

  bool applyProfileDetails(HandshakeAccountInfo info, String rawJson) {
    final json = _parsePortalResponse(rawJson);
    if (json == null) return false;
    var updated = false;
    updated = _setIfNotBlank(
          rawJson,
          () => info.profileJson,
          (value) => info.profileJson = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          deriveExpiryDate(json),
          () => info.expireDate,
          (value) => info.expireDate = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          deriveAccountStatus(json).name,
          () => info.accountStatus?.name,
          (value) => info.accountStatus = HandshakeAccountStatus.values
              .firstWhere((status) => status.name == value),
        ) ||
        updated;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(json['tariff_plan']),
            _string(json['tariff_plan_id']),
          ]),
          () => info.tariffPlan,
          (value) => info.tariffPlan = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          _string(json['tariff_name']),
          () => info.tariffName,
          (value) => info.tariffName = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(json['default_timezone']),
            _string(json['timezone']),
          ]),
          () => info.defaultTimezone,
          (value) => info.defaultTimezone = value,
        ) ||
        updated;
    updated = applyAllowedStbTypes(info, json) || updated;
    updated = applyPasswordHashes(info, json) || updated;
    return updated;
  }

  bool applyAccountInfoDetails(HandshakeAccountInfo info, String rawJson) {
    final root = _parsePortalResponse(rawJson);
    if (root == null) return false;
    final nested = root['account_info'];
    final accountInfo = nested is Map ? _stringKeyed(nested) : root;
    var updated = false;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(accountInfo['account_info']),
            _string(accountInfo['account_balance']),
            _string(accountInfo['balance']),
            _string(root['account_info']),
            _string(root['account_balance']),
            _string(root['balance']),
          ]),
          () => info.accountBalance,
          (value) => info.accountBalance = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(accountInfo['tariff_name']),
            _string(root['tariff_name']),
          ]),
          () => info.tariffName,
          (value) => info.tariffName = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(accountInfo['tariff_plan']),
            _string(root['tariff_plan']),
          ]),
          () => info.tariffPlan,
          (value) => info.tariffPlan = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          firstNonBlank([
            _string(accountInfo['default_timezone']),
            _string(root['default_timezone']),
            _string(accountInfo['timezone']),
            _string(root['timezone']),
          ]),
          () => info.defaultTimezone,
          (value) => info.defaultTimezone = value,
        ) ||
        updated;
    final expiry = firstNonBlank([
      normalizeAccountInfoExpiry(_string(accountInfo['end_date'])),
      normalizeAccountInfoExpiry(_string(root['end_date'])),
      normalizeAccountInfoExpiry(_string(accountInfo['phone'])),
      normalizeAccountInfoExpiry(_string(root['phone'])),
    ]);
    updated = _setIfNotBlank(
          expiry,
          () => info.expireDate,
          (value) => info.expireDate = value,
        ) ||
        updated;
    updated = applyAllowedStbTypes(info, accountInfo) || updated;
    if (!identical(accountInfo, root)) {
      updated = applyAllowedStbTypes(info, root) || updated;
    }
    updated = applyPasswordHashes(info, accountInfo) || updated;
    if (!identical(accountInfo, root)) {
      updated = applyPasswordHashes(info, root) || updated;
    }
    return updated;
  }

  bool applyAllowedStbTypes(
    HandshakeAccountInfo info,
    Map<String, Object?> json,
  ) {
    var updated = false;
    final allowed = normalizeArray(_asList(json['allowed_stb_types']));
    final recording = normalizeArray(
      _asList(json['allowed_stb_types_for_local_recording']),
    );
    updated = _setIfNotBlank(
          allowed,
          () => info.allowedStbTypesJson,
          (value) => info.allowedStbTypesJson = value,
        ) ||
        updated;
    updated = _setIfNotBlank(
          recording,
          () => info.allowedStbTypesForLocalRecordingJson,
          (value) => info.allowedStbTypesForLocalRecordingJson = value,
        ) ||
        updated;
    if (allowed.isNotEmpty) {
      final preferred = selectPreferredStbType(allowed);
      if (preferred.isEmpty) {
        if ((info.preferredStbType ?? '').trim().isNotEmpty) {
          info.preferredStbType = '';
          updated = true;
        }
      } else if (preferred != info.preferredStbType) {
        info.preferredStbType = preferred;
        updated = true;
      }
    }
    return updated;
  }

  bool applyPasswordHashes(
    HandshakeAccountInfo info,
    Map<String, Object?> json,
  ) {
    var updated = false;
    updated = _updatePasswordHash(
          _string(json['pass']),
          () => info.passHash,
          (value) => info.passHash = value,
        ) ||
        updated;
    updated = _updatePasswordHash(
          _string(json['parent_password']),
          () => info.parentPasswordHash,
          (value) => info.parentPasswordHash = value,
        ) ||
        updated;
    updated = _updatePasswordHash(
          _string(json['password']),
          () => info.passwordHash,
          (value) => info.passwordHash = value,
        ) ||
        updated;
    updated = _updatePasswordHash(
          _string(json['settings_password']),
          () => info.settingsPasswordHash,
          (value) => info.settingsPasswordHash = value,
        ) ||
        updated;
    updated = _updatePasswordHash(
          _string(json['account_page_by_password']),
          () => info.accountPagePasswordHash,
          (value) => info.accountPagePasswordHash = value,
        ) ||
        updated;
    return updated;
  }

  bool verifyPassword(String raw, String? storedHash) {
    if (raw.trim().isEmpty || storedHash == null || storedHash.trim().isEmpty) {
      return false;
    }
    final parts = storedHash.split(r'$');
    if (parts.length != 4 || parts[0] != _passwordHashPrefix) return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0 || iterations > 1000000) {
      return false;
    }
    try {
      final salt = base64Decode(parts[2]);
      final expected = base64Decode(parts[3]);
      final actual = _pbkdf2(utf8.encode(raw), salt, iterations, expected.length);
      return slowEquals(expected, actual);
    } on FormatException {
      return false;
    }
  }

  bool _updatePasswordHash(
    String raw,
    String? Function() current,
    void Function(String) set,
  ) {
    if (raw.trim().isEmpty) return false;
    final existing = current();
    if (existing != null && existing.trim().isNotEmpty && verifyPassword(raw, existing)) {
      return false;
    }
    final hashed = hashPassword(raw);
    if (hashed.isEmpty) return false;
    set(hashed);
    return true;
  }

  Uint8List _pbkdf2(List<int> password, List<int> salt, int iterations, int length) {
    final hmac = Hmac(sha256, password);
    final result = Uint8List(length);
    final blockCount = (length + 31) ~/ 32;
    var outputOffset = 0;
    for (var block = 1; block <= blockCount; block++) {
      final blockBytes = [
        ...salt,
        (block >> 24) & 0xff,
        (block >> 16) & 0xff,
        (block >> 8) & 0xff,
        block & 0xff,
      ];
      var u = hmac.convert(blockBytes).bytes;
      final accumulator = List<int>.of(u);
      for (var iteration = 1; iteration < iterations; iteration++) {
        u = hmac.convert(u).bytes;
        for (var index = 0; index < accumulator.length; index++) {
          accumulator[index] ^= u[index];
        }
      }
      final take = min(accumulator.length, length - outputOffset);
      result.setRange(outputOffset, outputOffset + take, accumulator);
      outputOffset += take;
    }
    return result;
  }

  bool _setIfNotBlank(
    String? value,
    String? Function() current,
    void Function(String) set,
  ) {
    if (value == null || value.trim().isEmpty || value == current()) {
      return false;
    }
    set(value);
    return true;
  }

  bool _updateIfNotBlank(
    String? value,
    String? current,
    void Function(String) set,
  ) => _setIfNotBlank(value, () => current, set);

  String _normalizeExpiry(String value) {
    final trimmed = value.trim();
    return trimmed == '0000-00-00 00:00:00' || trimmed == '0' ? '' : trimmed;
  }

  Map<String, Object?>? _parsePortalResponse(String rawJson) {
    if (rawJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final root = _stringKeyed(decoded);
      final js = root['js'];
      return js is Map ? _stringKeyed(js) : root;
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> _stringKeyed(Map values) => {
    for (final entry in values.entries) entry.key.toString(): entry.value,
  };

  List<Object?> _asList(Object? value) => value is List ? value : const [];

  List<String> _decodeStringArray(String? value) {
    if (value == null || value.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(value);
      if (decoded is! List) return const [];
      return [for (final item in decoded) if (item != null) item.toString()];
    } on FormatException {
      return const [];
    }
  }

  String _string(Object? value) => value == null ? '' : value.toString();

  int _intOr(String? value, int fallback) =>
      int.tryParse(value ?? '') ?? fallback;

  DateTime? _makeDate(
    int year,
    int month,
    int day,
    int hour,
    int minute,
    int second,
  ) {
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        second < 0 ||
        second > 59) {
      return null;
    }
    final date = DateTime.utc(year, month, day, hour, minute, second);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  String _canonicalDate(DateTime? value) =>
      value == null ? '' : _formatDateTime(value);

  String _formatDateTime(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')} '
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}:'
      '${value.second.toString().padLeft(2, '0')}';
}
