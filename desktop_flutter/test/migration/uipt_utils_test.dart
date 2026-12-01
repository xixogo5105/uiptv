import 'package:desktop_flutter/backend/provider_utilities.dart';
import 'package:test/test.dart';

void main() {
  group('UiptUtilsTest', () {
    test('validatesUrlsMacsAndXtreamLinks', () {
      expect(
        ProviderUtilities.isValidUrl(
          'http://example.test/get.php?username=u&password=p',
        ),
        isTrue,
      );
      expect(ProviderUtilities.isValidUrl('not a url'), isFalse);
      expect(ProviderUtilities.isValidMacAddress('00:1A:79:AA:BB:CC'), isTrue);
      expect(ProviderUtilities.isValidMacAddress('001A.79AA.BBCC'), isTrue);
      expect(ProviderUtilities.isValidMacAddress('bad'), isFalse);
      expect(ProviderUtilities.isValidMacAddress(''), isFalse);
      expect(ProviderUtilities.isValidMacAddress(null), isFalse);

      const xtream =
          'http://host.test/get.php?username=user&password=pass&type=m3u';
      expect(ProviderUtilities.isValidXtreamLink(xtream), isTrue);
      expect(
        ProviderUtilities.isValidXtreamLink(
          'http://host.test/get.php?username=user',
        ),
        isFalse,
      );
      expect(ProviderUtilities.isValidXtreamLink('not a url'), isFalse);
      expect(ProviderUtilities.pathFromUrl(xtream), 'http://host.test/');
      expect(ProviderUtilities.usernameFromUrl(xtream), 'user');
      expect(ProviderUtilities.passwordFromUrl(xtream), 'pass');
      expect(ProviderUtilities.usernameFromUrl('bad url'), 'bad url');
      expect(ProviderUtilities.passwordFromUrl('bad url'), 'bad url');
      expect(ProviderUtilities.pathFromUrl(null), isNull);
    });

    test('namesAndSanitizesText', () {
      expect(
        ProviderUtilities.nameFromUrl('http://example.test/path'),
        'example.test',
      );
      expect(
        ProviderUtilities.nameFromUrl('file:///tmp/playlist.m3u8'),
        'playlist.m3u8',
      );
      expect(ProviderUtilities.nameFromUrl('bad url'), 'bad url');
      expect(
        ProviderUtilities.replaceNonPrintableCharacters('A\u0000B'),
        'A B',
      );
      expect(ProviderUtilities.sanitizeStalkerText(null), '');
      expect(
        ProviderUtilities.sanitizeStalkerText('\u{1D407}\u{1D422}\u2777'),
        'Hi2',
      );
    });

    test('sanitizeStalkerTextMapsKnownDecorativeCodepoints', () {
      const input =
          '\u{1D400}\u{1D41A}\u{1D7CE}\u{1F150}\u{1F170}'
          '\u029C\u{1D0F}\u{1D1B}\u{1D07}\u{1D00}\u029F\u{1D18}\u0280'
          '\u{1D1C}\u0274\u{1D0D}\u026A\u{1D04}\u{1D20}\u{1D05}'
          '\u2776\u2777\u278C'
          '\u279F\u27A4\u27D0\u{1F511}\u{1F194}\u{1F4DD}\u{1F538}'
          '\u25CF\u251C\u2500\u2502\u2570\u256D\u{1F3C1}\u23F0'
          '\u{1F47D}\u{1F510}\u{1FA62}\u{1F3AF}\u{1F4EE}\u{1F310}\u26D1'
          '\u{1F30D}\u269C\u2620\u2605\u2606\u{1F5A5}';

      expect(
        ProviderUtilities.sanitizeStalkerText(input),
        'Aa0AAHOTEALPRUNMICVD123                            ',
      );
      expect(ProviderUtilities.sanitizeStalkerText('Plain'), 'Plain');
    });

    test('uniqueNameFromUrlIncrementsUntilAvailable', () {
      final existing = {'example.test', 'example.test(2)'};
      expect(
        ProviderUtilities.uniqueNameFromUrl(
          'http://example.test/path',
          existing.contains,
        ),
        'example.test(3)',
      );
      expect(
        ProviderUtilities.uniqueNameFromUrl('bad url', existing.contains),
        'bad url',
      );
    });

    test('uniqueNameFromUrlUsesBaseNameForFirstAccount', () {
      expect(
        ProviderUtilities.uniqueNameFromUrl(
          'http://example.test/path',
          (_) => false,
        ),
        'example.test',
      );
    });
  });
}
