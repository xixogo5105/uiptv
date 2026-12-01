const accountPinSvgStemPath =
    'm 289.99122,309.99418 c -0.66028,0.58344 -50.08221,-43.19021 -52.50936,-45.29992 -2.42734,-2.10956 -51.06934,-43.57426 -52.83626,-46.26739 -1.76673,-2.69328 13.04928,-12.78624 13.70956,-13.36969 0.66024,-0.58341 12.52054,-14.06148 14.94736,-11.95215 2.42733,2.10957 37.03325,55.97684 38.80018,58.66996 1.76673,2.69328 38.54876,57.6358 37.88852,58.21919 z';
const accountPinSvgHeadPath =
    'm 56.34936,106.22036 c 20.30938,0.88278 45.68909,32.12704 73.173,75.95489 18.76942,29.93108 45.31357,11.58173 54.19751,2.7927 8.31501,-8.2259 25.42173,-32.179 -3.72915,-51.99008 -42.68539,-29.00919 -72.93354,-55.50764 -73.173,-75.954905 L 81.58356,81.621661 Z';
const accountPinSvgStemFill = '#cad2d2';
const accountPinSvgHeadFill = '#e30000';
const accountPinSvgViewBox = '0 0 320 320';
const accountPinSvgScale = 0.075;

class AccountResolverSource {
  const AccountResolverSource({
    required this.accountName,
    required this.databaseId,
    required this.providerType,
    required this.pinToTop,
    required this.webPlaybackProxy,
    required this.cacheEnabled,
  });

  final String accountName;
  final String databaseId;
  final String providerType;
  final bool pinToTop;
  final bool webPlaybackProxy;
  final bool cacheEnabled;
}

class AccountResolverRow {
  const AccountResolverRow({
    required this.accountName,
    required this.databaseId,
    required this.providerType,
    required this.pinToTop,
    required this.webPlaybackProxy,
    required this.cacheEnabled,
    required this.pinSvgHeadPath,
    required this.pinSvgStemPath,
    required this.pinSvgHeadFill,
    required this.pinSvgStemFill,
    required this.pinSvgViewBox,
    required this.pinSvgScale,
  });

  final String accountName;
  final String databaseId;
  final String providerType;
  final bool pinToTop;
  final bool webPlaybackProxy;
  final bool cacheEnabled;
  final String pinSvgHeadPath;
  final String pinSvgStemPath;
  final String pinSvgHeadFill;
  final String pinSvgStemFill;
  final String pinSvgViewBox;
  final double pinSvgScale;
}

class AccountResolver {
  const AccountResolver();

  List<AccountResolverRow> resolveAccounts(
    List<AccountResolverSource> accounts,
  ) => [
    for (final account in accounts)
      AccountResolverRow(
        accountName: account.accountName,
        databaseId: account.databaseId,
        providerType: account.providerType,
        pinToTop: account.pinToTop,
        webPlaybackProxy: account.webPlaybackProxy,
        cacheEnabled: account.cacheEnabled,
        pinSvgHeadPath: accountPinSvgHeadPath,
        pinSvgStemPath: accountPinSvgStemPath,
        pinSvgHeadFill: accountPinSvgHeadFill,
        pinSvgStemFill: accountPinSvgStemFill,
        pinSvgViewBox: accountPinSvgViewBox,
        pinSvgScale: accountPinSvgScale,
      ),
  ];
}
