import 'dart:io';

import 'package:desktop_flutter/backend/server_addressing.dart';
import 'package:test/test.dart';

void main() {
  const ServerConfiguration defaults = (
    httpPort: null,
    httpsEnabled: null,
    httpsPort: null,
  );

  group('ServerUrlUtilTest', () {
    test('testGetLocalServerUrl_Default', () {
      final addressing = ServerAddressing(
        readConfiguration: () => defaults,
        lanEnabled: () => false,
      );
      final host = addressing.publishedHost;

      expect(addressing.localUrl, 'http://$host:8888');
      expect(addressing.loopbackUrl, 'http://127.0.0.1:8888');
      expect(addressing.secureLocalUrl, 'https://$host:8443');
      expect(addressing.secureLoopbackUrl, 'https://127.0.0.1:8443');
      expect(addressing.httpsEnabled, isFalse);
      expect(addressing.localUrl, isNot(contains('0.0.0.0')));
      expect(addressing.bindAddresses, isNot(contains('0.0.0.0')));
    });

    test('testGetLocalServerUrl_CustomPort', () {
      final addressing = ServerAddressing(
        readConfiguration: () =>
            (httpPort: '9090', httpsEnabled: null, httpsPort: null),
        lanEnabled: () => false,
      );
      final host = addressing.publishedHost;

      expect(addressing.localUrl, 'http://$host:9090');
      expect(addressing.loopbackUrl, 'http://127.0.0.1:9090');
      expect(addressing.secureLocalUrl, 'https://$host:8443');
      expect(addressing.secureLoopbackUrl, 'https://127.0.0.1:8443');
    });

    test('secureServerUrl_usesConfiguredHttpsPortWhenEnabled', () {
      final addressing = ServerAddressing(
        readConfiguration: () =>
            (httpPort: null, httpsEnabled: true, httpsPort: '9443'),
        lanEnabled: () => false,
      );
      final host = addressing.publishedHost;

      expect(addressing.httpsEnabled, isTrue);
      expect(addressing.secureLocalUrl, 'https://$host:9443');
      expect(addressing.secureLoopbackUrl, 'https://127.0.0.1:9443');
    });

    test('getLocalServerUrl_fallsBackWhenConfigurationFails', () {
      final addressing = ServerAddressing(
        readConfiguration: () => throw StateError('db unavailable'),
        lanEnabled: () => false,
      );
      final host = addressing.publishedHost;

      expect(addressing.localUrl, 'http://$host:8888');
      expect(addressing.loopbackUrl, 'http://127.0.0.1:8888');
      expect(addressing.secureLocalUrl, 'https://$host:8443');
      expect(addressing.secureLoopbackUrl, 'https://127.0.0.1:8443');
    });

    test('serverBindAddresses_includePublishedHostAndLoopbackOnly', () {
      final addressing = ServerAddressing(
        readConfiguration: () => defaults,
        lanEnabled: () => false,
      );

      expect(addressing.publishedHost, '127.0.0.1');
      expect(addressing.bindAddresses, ['127.0.0.1']);
      expect(addressing.bindAddresses, contains(addressing.publishedHost));
      expect(addressing.isLocalHost(addressing.publishedHost), isTrue);
      expect(addressing.isLocalHost('203.0.113.10'), isFalse);
      expect(addressing.bindAddresses, isNot(contains('0.0.0.0')));
    });

    test('httpBindRemainsLoopbackWhenLanAccessIsEnabled', () {
      final addressing = ServerAddressing(
        readConfiguration: () => defaults,
        lanEnabled: () => true,
      );

      expect(addressing.httpBindAddresses, ['127.0.0.1']);
      expect(addressing.bindAddresses, contains('127.0.0.1'));
      expect(
        addressing.bindAddresses,
        everyElement(predicate<String>(isLoopbackOrSiteLocal)),
      );
    });
  });

  group('LanAccessSettingsTest', () {
    test('isDisabledByDefaultAndStoresOnlyAHashOfThePairingKey', () {
      final preferences = <String, String>{};
      final settings = LanAccessSettings(preferences);
      expect(settings.isEnabled, isFalse);

      final key = settings.enableAndCreateAccessKey();

      expect(settings.isEnabled, isTrue);
      expect(key, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      expect(settings.isAuthorized(key), isTrue);
      expect(settings.isAuthorized('${key}x'), isFalse);
      expect(preferences.values, isNot(contains(key)));
    });

    test('disablingRevokesTheCurrentPairingKey', () {
      final settings = LanAccessSettings({});
      final key = settings.enableAndCreateAccessKey();

      settings.disable();

      expect(settings.isEnabled, isFalse);
      expect(settings.isAuthorized(key), isFalse);
    });
  });
}

bool isLoopbackOrSiteLocal(String value) {
  final address = InternetAddress.tryParse(value);
  if (address == null) return false;
  if (address.isLoopback) return true;

  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv6) {
    return bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0xc0;
  }
  return bytes[0] == 10 ||
      (bytes[0] == 172 && (bytes[1] & 0xf0) == 16) ||
      (bytes[0] == 192 && bytes[1] == 168);
}
