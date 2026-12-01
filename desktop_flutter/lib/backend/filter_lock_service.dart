import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class FilterLockConfiguration {
  FilterLockConfiguration({
    this.filterLockHash,
    this.filterLockUnlockDurationMinutes = '15',
  });

  String? filterLockHash;
  String filterLockUnlockDurationMinutes;
}

/// Manages the local parental filter password and its temporary unlock window.
class FilterLockService {
  const FilterLockService();

  static const String _hashPrefix = 'pbkdf2-sha256';
  static const int _iterations = 600000;
  static const int _saltBytes = 32;
  static const int _hashBytes = 32;
  static const int _minimumPasswordLength = 6;
  static const Duration _unlockWindow = Duration(minutes: 10);

  static String? _currentHash;
  static String? _unlockedHashSnapshot;
  static DateTime? _unlockedUntil;

  /// Synchronizes the persisted hash before serving an API request. A changed
  /// password invalidates the existing process-local unlock window.
  void synchronizeHash(String? hash) {
    if (_currentHash != hash) {
      _currentHash = hash;
      clearUnlockSession();
    }
  }

  void applyInitialPassword(
    FilterLockConfiguration configuration,
    String password,
  ) {
    _requireStrongPassword(password);
    final hash = _hashPassword(password);
    configuration.filterLockHash = hash;
    _currentHash = hash;
    clearUnlockSession();
  }

  void applyPasswordChange(
    FilterLockConfiguration configuration,
    String currentPassword,
    String newPassword,
  ) {
    final existingHash = _currentHash ?? configuration.filterLockHash;
    if (_blank(existingHash)) {
      throw ArgumentError('filterLockPasswordNotSet');
    }
    if (!_verifyPassword(currentPassword, existingHash!)) {
      throw ArgumentError('filterLockCurrentPasswordInvalid');
    }
    _requireStrongPassword(newPassword);
    final hash = _hashPassword(newPassword);
    configuration.filterLockHash = hash;
    _currentHash = hash;
    clearUnlockSession();
  }

  void clearPassword(
    FilterLockConfiguration configuration,
    String currentPassword,
  ) {
    final existingHash = _currentHash ?? configuration.filterLockHash;
    if (_blank(existingHash)) {
      throw ArgumentError('filterLockPasswordNotSet');
    }
    if (!_verifyPassword(currentPassword, existingHash!)) {
      throw ArgumentError('filterLockCurrentPasswordInvalid');
    }
    configuration.filterLockHash = null;
    _currentHash = null;
    clearUnlockSession();
  }

  bool unlockWithPassword(String password) {
    final hash = _currentHash;
    if (_blank(hash)) return true;
    if (!_verifyPassword(password, hash!)) return false;
    _unlockedHashSnapshot = hash;
    _unlockedUntil = DateTime.now().add(_unlockWindow);
    return true;
  }

  bool get isUnlocked {
    final hash = _currentHash;
    if (_blank(hash)) return true;
    if (hash != _unlockedHashSnapshot) {
      clearUnlockSession();
      return false;
    }
    final expiry = _unlockedUntil;
    if (expiry == null || !DateTime.now().isBefore(expiry)) {
      clearUnlockSession();
      return false;
    }
    return true;
  }

  bool get hasPasswordConfigured => !_blank(_currentHash);

  void clearUnlockSession() {
    _unlockedHashSnapshot = null;
    _unlockedUntil = null;
  }

  void _requireStrongPassword(String password) {
    if (password.trim().length < _minimumPasswordLength) {
      throw ArgumentError('filterLockPasswordTooShort');
    }
  }

  String _hashPassword(String password) {
    final random = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(_saltBytes, (_) => random.nextInt(256)),
    );
    final derived = _derive(password, salt, _iterations, _hashBytes);
    return '$_hashPrefix\$$_iterations\$${base64.encode(salt)}\$${base64.encode(derived)}';
  }

  bool _verifyPassword(String password, String storedHash) {
    if (password.isEmpty || _blank(storedHash)) return false;
    final parts = storedHash.split('\$');
    if (parts.length != 4 || parts[0] != _hashPrefix) return false;
    try {
      final iterations = int.parse(parts[1]);
      if (iterations < 1 || iterations > 2000000) return false;
      final salt = base64.decode(parts[2]);
      final expected = base64.decode(parts[3]);
      if (expected.isEmpty || expected.length > 64) return false;
      final actual = _derive(password, salt, iterations, expected.length);
      return _constantTimeEquals(expected, actual);
    } on FormatException {
      return false;
    }
  }

  Uint8List _derive(
    String password,
    Uint8List salt,
    int iterations,
    int length,
  ) {
    final passwordBytes = Uint8List.fromList(utf8.encode(password));
    final hmac = Hmac(sha256, passwordBytes);
    final output = BytesBuilder(copy: false);
    final blockCount = (length + 31) ~/ 32;
    for (var block = 1; block <= blockCount; block++) {
      final saltAndIndex = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt);
      final data = ByteData.sublistView(saltAndIndex);
      data.setUint32(salt.length, block, Endian.big);
      var u = Uint8List.fromList(hmac.convert(saltAndIndex).bytes);
      final accumulator = Uint8List.fromList(u);
      for (var round = 1; round < iterations; round++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var index = 0; index < accumulator.length; index++) {
          accumulator[index] ^= u[index];
        }
      }
      output.add(accumulator);
    }
    passwordBytes.fillRange(0, passwordBytes.length, 0);
    return Uint8List.fromList(output.takeBytes().sublist(0, length));
  }

  bool _constantTimeEquals(List<int> left, List<int> right) {
    var difference = left.length ^ right.length;
    final length = max(left.length, right.length);
    for (var index = 0; index < length; index++) {
      difference |=
          (index < left.length ? left[index] : 0) ^
          (index < right.length ? right[index] : 0);
    }
    return difference == 0;
  }

  bool _blank(String? value) => value == null || value.trim().isEmpty;
}
