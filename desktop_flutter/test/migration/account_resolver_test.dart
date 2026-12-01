import 'package:desktop_flutter/backend/account_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('AccountResolverTest', () {
    test('resolveAccounts_includesPinMetadata', () {
      const account = AccountResolverSource(
        accountName: 'acc-pin',
        databaseId: 'acc-pin-db',
        providerType: 'M3U8_URL',
        pinToTop: true,
        webPlaybackProxy: true,
        cacheEnabled: true,
      );

      final rows = const AccountResolver().resolveAccounts(const [account]);
      final row = rows.firstWhere(
        (candidate) => candidate.accountName == 'acc-pin',
      );

      expect(row.pinToTop, isTrue);
      expect(row.webPlaybackProxy, isTrue);
      expect(row.pinSvgHeadPath, accountPinSvgHeadPath);
      expect(row.pinSvgStemPath, accountPinSvgStemPath);
      expect(row.pinSvgHeadFill, accountPinSvgHeadFill);
      expect(row.pinSvgStemFill, accountPinSvgStemFill);
      expect(row.pinSvgViewBox, accountPinSvgViewBox);
      expect(row.pinSvgScale, accountPinSvgScale);
    });

    test('resolveAccounts_preservesUnpinnedFlag', () {
      const account = AccountResolverSource(
        accountName: 'acc-unpinned',
        databaseId: 'acc-unpinned-db',
        providerType: 'XTREME_API',
        pinToTop: false,
        webPlaybackProxy: false,
        cacheEnabled: true,
      );

      final rows = const AccountResolver().resolveAccounts(const [account]);
      final row = rows.firstWhere(
        (candidate) => candidate.accountName == 'acc-unpinned',
      );

      expect(row.pinToTop, isFalse);
    });
  });
}
