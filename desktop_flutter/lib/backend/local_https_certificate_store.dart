import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart' as basic_utils;
import 'package:crypto/crypto.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart' show RSAPrivateKey, RSAPublicKey;

import 'secure_temp_file_support.dart';

/// X.509 identity used by the local HTTPS listener.
class LocalHttpsCertificate {
  const LocalHttpsCertificate({
    required this.fingerprint,
    required this.publicKey,
    required this.subjectAlternativeNames,
    required this.certificatePem,
    required this.privateKeyPem,
    required this.protection,
  });

  final String fingerprint;
  final Object publicKey;
  final Set<String> subjectAlternativeNames;
  final Uint8List certificatePem;
  final Uint8List privateKeyPem;
  final String protection;

  /// Accepts a peer only when the complete certificate fingerprint matches
  /// this stored identity and the requested hostname is present in its SANs.
  /// This supports explicit certificate pinning for the local self-signed TLS
  /// listener without accepting arbitrary invalid certificates.
  bool acceptsPeer(X509Certificate peer, String hostname) =>
      peerMatchesFingerprint(peer, hostname, fingerprint);

  static bool peerMatchesFingerprint(
    X509Certificate peer,
    String hostname,
    String expectedFingerprint,
  ) =>
      peerFingerprintForHost(peer, hostname) ==
      _normalizeFingerprint(expectedFingerprint);

  static String? peerFingerprintForHost(
    X509Certificate peer,
    String hostname,
  ) {
    if (
        DateTime.now().toUtc().isBefore(peer.startValidity.toUtc()) ||
        DateTime.now().toUtc().isAfter(peer.endValidity.toUtc())) {
      return null;
    }
    try {
      final parsed = basic_utils.X509Utils.x509CertificateFromPem(peer.pem);
      final names =
          parsed.tbsCertificate?.extensions?.subjectAlternativNames ??
          const <String>[];
      if (!names.any((name) => _sameHost(name, hostname))) return null;
      return _normalizeFingerprint(
        _formatFingerprintForPeer(sha256.convert(peer.der).bytes),
      );
    } on Object {
      return null;
    }
  }

  static bool _sameHost(String left, String right) {
    final leftAddress = InternetAddress.tryParse(left);
    final rightAddress = InternetAddress.tryParse(right);
    if (leftAddress != null || rightAddress != null) {
      return leftAddress != null &&
          rightAddress != null &&
          leftAddress.type == rightAddress.type &&
          _bytesEqual(leftAddress.rawAddress, rightAddress.rawAddress);
    }
    return left.toLowerCase() == right.toLowerCase();
  }

  static bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static String _formatFingerprintForPeer(List<int> bytes) => bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');

  static String _normalizeFingerprint(String value) =>
      value.replaceAll(':', '').replaceAll(RegExp(r'\s+'), '').toUpperCase();
}

/// Persists a self-signed local HTTPS certificate and extends its SAN list
/// without replacing the associated private key.
class LocalHttpsCertificateStore {
  LocalHttpsCertificateStore({Directory? storageDirectory})
    : storageDirectory =
          (storageDirectory ?? _defaultStorageDirectory()).absolute;

  static const String keyStoreFilename = 'uiptv-local-https.p12';
  static const String protectionFilename = 'uiptv-local-https.bin';
  static const String alias = 'uiptv-local-https';

  final Directory storageDirectory;

  File get keyStoreFile => File(_join(storageDirectory.path, keyStoreFilename));
  File get protectionFile =>
      File(_join(storageDirectory.path, protectionFilename));

  LocalHttpsCertificate certificateForHosts(Iterable<String> bindHosts) {
    storageDirectory.createSync(recursive: true);
    _restrictDirectory(storageDirectory);
    final protection = _loadOrCreateProtection();
    var privateKeyPem = '';
    String? certificatePem;

    if (keyStoreFile.existsSync()) {
      _restrictFile(keyStoreFile);
      try {
        final pems = basic_utils.Pkcs12Utils.parsePkcs12(
          Uint8List.fromList(keyStoreFile.readAsBytesSync()),
          password: protection,
        );
        privateKeyPem = pems.firstWhere(_isPrivateKeyPem);
        certificatePem = pems.firstWhere(_isCertificatePem);
      } on Object catch (error) {
        throw FileSystemException(
          'The existing local HTTPS keystore could not be opened; it was preserved: $error',
          keyStoreFile.path,
        );
      }
    }

    final requiredHosts = _certificateHosts(bindHosts);
    if (certificatePem != null) {
      final names = _subjectAlternativeNames(certificatePem);
      if (!_containsAllHosts(names, requiredHosts)) {
        final privateKey = basic_utils.CryptoUtils.rsaPrivateKeyFromPem(
          privateKeyPem,
        );
        certificatePem = _generateCertificate(privateKey, requiredHosts);
      }
    } else {
      final pair = basic_utils.CryptoUtils.generateRSAKeyPair(keySize: 2048);
      final privateKey = pair.privateKey as RSAPrivateKey;
      final publicKey = pair.publicKey as RSAPublicKey;
      privateKeyPem = basic_utils.CryptoUtils.encodeRSAPrivateKeyToPem(
        privateKey,
      );
      certificatePem = _generateCertificate(
        privateKey,
        requiredHosts,
        publicKey: publicKey,
      );
    }

    final p12 = basic_utils.Pkcs12Utils.generatePkcs12(
      privateKeyPem,
      [certificatePem],
      password: protection,
      friendlyName: alias,
    );
    _saveKeyStoreAtomically(p12);

    final parsedNames = _subjectAlternativeNames(certificatePem);
    final certificateDer = basic_utils.CryptoUtils.getBytesFromPEMString(
      certificatePem,
    );
    final publicKey = basic_utils.CryptoUtils.encodeRSAPublicKeyToPem(
      basic_utils.CryptoUtils.rsaPrivateKeyFromPem(privateKeyPem).letPublicKey,
    );
    return LocalHttpsCertificate(
      fingerprint: _formatFingerprint(sha256.convert(certificateDer).bytes),
      publicKey: publicKey,
      subjectAlternativeNames: Set.unmodifiable(parsedNames),
      certificatePem: Uint8List.fromList(utf8.encode(certificatePem)),
      privateKeyPem: Uint8List.fromList(utf8.encode(privateKeyPem)),
      protection: protection,
    );
  }

  bool filesAreOwnerOnly() {
    if (!storageDirectory.existsSync() ||
        !keyStoreFile.existsSync() ||
        !protectionFile.existsSync()) {
      return false;
    }
    if (Platform.isWindows) return true;
    return _hasMode(storageDirectory, 0x1c0) &&
        _hasMode(keyStoreFile, 0x180) &&
        _hasMode(protectionFile, 0x180);
  }

  String _loadOrCreateProtection() {
    if (protectionFile.existsSync()) {
      _restrictFile(protectionFile);
      final value = protectionFile.readAsStringSync().trim();
      if (value.isEmpty) {
        throw const FileSystemException(
          'The local HTTPS protection file is empty; existing key material was preserved.',
        );
      }
      return value;
    }
    if (keyStoreFile.existsSync()) {
      throw FileSystemException(
        'The local HTTPS protection file is missing; existing key material was preserved. Restore $protectionFilename from backup before enabling HTTPS.',
        protectionFile.path,
      );
    }
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final value = base64Url.encode(bytes).replaceAll('=', '');
    protectionFile.writeAsStringSync(value, flush: true);
    _restrictFile(protectionFile);
    return value;
  }

  String _generateCertificate(
    RSAPrivateKey privateKey,
    Set<String> hosts, {
    RSAPublicKey? publicKey,
  }) {
    publicKey ??= RSAPublicKey(privateKey.modulus!, privateKey.publicExponent!);
    final algorithm = ASN1Sequence(
      elements: [
        ASN1ObjectIdentifier.fromIdentifierString('1.2.840.113549.1.1.11'),
        ASN1Null(),
      ],
    );
    final subject = ASN1Sequence(
      elements: [
        ASN1Set(
          elements: [
            ASN1Sequence(
              elements: [
                ASN1ObjectIdentifier.fromIdentifierString('2.5.4.3'),
                ASN1PrintableString(stringValue: 'UIPTV Local HTTPS'),
              ],
            ),
          ],
        ),
      ],
    );
    final now = DateTime.now().toUtc();
    final publicKeyParser = ASN1Parser(
      basic_utils.CryptoUtils.encodeRSAPublicKeyToDERBytes(publicKey),
    );
    final subjectPublicKeyInfo = publicKeyParser.nextObject();
    final tbsCertificate = ASN1Sequence(
      elements: [
        ASN1Sequence(tag: 0xa0, elements: [ASN1Integer.fromtInt(2)]),
        ASN1Integer(_randomSerial()),
        algorithm,
        subject,
        ASN1Sequence(
          elements: [
            _generalizedTime(now.subtract(const Duration(days: 1))),
            _generalizedTime(now.add(const Duration(days: 3650))),
          ],
        ),
        subject,
        subjectPublicKeyInfo,
        ASN1Sequence(
          tag: 0xa3,
          elements: [ASN1Sequence(elements: _certificateExtensions(hosts))],
        ),
      ],
    );
    final tbsDer = tbsCertificate.encode();
    final signature = basic_utils.CryptoUtils.rsaSign(
      privateKey,
      tbsDer,
      algorithmName: 'SHA-256/RSA',
    );
    final certificateDer = ASN1Sequence(
      elements: [
        tbsCertificate,
        algorithm,
        ASN1BitString(stringValues: signature)..unusedbits = 0,
      ],
    ).encode();
    return _pemEncode(certificateDer, 'CERTIFICATE');
  }

  List<ASN1Object> _certificateExtensions(Set<String> hosts) {
    final names = ASN1Sequence();
    for (final host in hosts) {
      final address = InternetAddress.tryParse(host);
      if (address != null) {
        final ipName = ASN1Object(tag: 0x87)
          ..valueBytes = Uint8List.fromList(address.rawAddress);
        names.add(ipName);
      } else if (_validDnsName.hasMatch(host)) {
        names.add(ASN1IA5String(stringValue: host, tag: 0x82));
      }
    }

    final sanExtension = _extension('2.5.29.17', names.encode());
    final basicConstraintsExtension = _extension(
      '2.5.29.19',
      ASN1Sequence(elements: [ASN1Boolean(true)]).encode(),
      critical: true,
    );
    final keyUsage = ASN1BitString(stringValues: [0xa4])..unusedbits = 2;
    final keyUsageExtension = _extension(
      '2.5.29.15',
      keyUsage.encode(),
      critical: true,
    );
    final extendedKeyUsage = ASN1Sequence(
      elements: [
        ASN1ObjectIdentifier.fromIdentifierString('1.3.6.1.5.5.7.3.1'),
      ],
    );
    final extendedKeyUsageExtension = _extension(
      '2.5.29.37',
      extendedKeyUsage.encode(),
    );
    return [
      sanExtension,
      basicConstraintsExtension,
      keyUsageExtension,
      extendedKeyUsageExtension,
    ];
  }

  ASN1Sequence _extension(
    String oid,
    List<int> value, {
    bool critical = false,
  }) => ASN1Sequence(
    elements: [
      ASN1ObjectIdentifier.fromIdentifierString(oid),
      if (critical) ASN1Boolean(true),
      ASN1OctetString(octets: Uint8List.fromList(value)),
    ],
  );

  Set<String> _subjectAlternativeNames(String certificatePem) {
    final data = basic_utils.X509Utils.x509CertificateFromPem(certificatePem);
    final names =
        data.tbsCertificate?.extensions?.subjectAlternativNames ??
        const <String>[];
    return names.toSet();
  }

  Set<String> _certificateHosts(Iterable<String> bindHosts) {
    final hosts = <String>{'localhost', '127.0.0.1', '::1'};
    for (final raw in bindHosts) {
      final host = raw.trim();
      if (host.isNotEmpty) hosts.add(host);
    }
    final hostname = Platform.localHostname.trim();
    if (hostname.isNotEmpty) hosts.add(hostname);
    return hosts;
  }

  bool _containsAllHosts(Set<String> present, Set<String> required) {
    final normalized = present.map(_normalizeHost).toSet();
    return required.map(_normalizeHost).every(normalized.contains);
  }

  String _normalizeHost(String host) {
    final address = InternetAddress.tryParse(host);
    if (address == null) return host.toLowerCase();
    return address.rawAddress
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  BigInt _randomSerial() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[0] &= 0x7f;
    if (bytes.every((byte) => byte == 0)) bytes[15] = 1;
    return BigInt.parse(
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    );
  }

  ASN1Object _generalizedTime(DateTime dateTime) {
    final value = dateTime.toUtc();
    final text =
        '${value.year.toString().padLeft(4, '0')}'
        '${value.month.toString().padLeft(2, '0')}'
        '${value.day.toString().padLeft(2, '0')}'
        '${value.hour.toString().padLeft(2, '0')}'
        '${value.minute.toString().padLeft(2, '0')}'
        '${value.second.toString().padLeft(2, '0')}Z';
    return ASN1Object(tag: 0x18)
      ..valueBytes = Uint8List.fromList(ascii.encode(text));
  }

  void _saveKeyStoreAtomically(List<int> bytes) {
    final temporary = File(
      _join(
        storageDirectory.path,
        '$alias-${Random.secure().nextInt(1 << 32).toRadixString(16)}.tmp',
      ),
    );
    try {
      temporary.writeAsBytesSync(bytes, flush: true);
      _restrictFile(temporary);
      try {
        temporary.renameSync(keyStoreFile.path);
      } on FileSystemException {
        if (keyStoreFile.existsSync()) keyStoreFile.deleteSync();
        temporary.renameSync(keyStoreFile.path);
      }
      _restrictFile(keyStoreFile);
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }

  void _restrictDirectory(Directory directory) {
    if (Platform.isWindows) {
      SecureTempFileSupport(applicationTempDirectory: storageDirectory)
          .ensureOwnerOnlyDirectoryAccess(directory);
      return;
    }
    _setMode(directory.path, '700', 0x1c0);
  }

  void _restrictFile(File file) {
    if (Platform.isWindows) {
      SecureTempFileSupport(applicationTempDirectory: storageDirectory)
          .ensureOwnerOnlyFileAccess(file);
      return;
    }
    _setMode(file.path, '600', 0x180);
  }

  void _setMode(String path, String mode, int expected) {
    final result = Process.runSync('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to restrict local HTTPS file access: ${result.stderr}',
        path,
      );
    }
    if (!_hasMode(File(path), expected)) {
      throw FileSystemException(
        'Unable to verify owner-only local HTTPS file access',
        path,
      );
    }
  }

  bool _hasMode(FileSystemEntity path, int expected) =>
      (FileStat.statSync(path.path).mode & 0x1ff) == expected;

  static bool _isPrivateKeyPem(String pem) =>
      pem.contains('-----BEGIN PRIVATE KEY-----') ||
      pem.contains('-----BEGIN RSA PRIVATE KEY-----');

  static bool _isCertificatePem(String pem) =>
      pem.contains('-----BEGIN CERTIFICATE-----');

  static String _pemEncode(List<int> der, String label) {
    final base64Text = base64.encode(der);
    final lines = <String>[];
    for (var offset = 0; offset < base64Text.length; offset += 64) {
      lines.add(
        base64Text.substring(offset, min(offset + 64, base64Text.length)),
      );
    }
    return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
  }

  static Directory _defaultStorageDirectory() {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return Directory(_join(home, '.uiptv'));
  }

  static String _formatFingerprint(List<int> bytes) => bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');

  static String _join(String parent, String child) =>
      parent.endsWith(Platform.pathSeparator)
      ? '$parent$child'
      : '$parent${Platform.pathSeparator}$child';

  static final RegExp _validDnsName = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?$',
  );
}

extension on RSAPrivateKey {
  RSAPublicKey get letPublicKey => RSAPublicKey(modulus!, publicExponent!);
}
