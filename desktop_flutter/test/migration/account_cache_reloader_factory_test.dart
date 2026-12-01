import 'package:desktop_flutter/backend/account_cache_reloader_factory.dart';
import 'package:test/test.dart';

void main() {
  group('AccountCacheReloaderFactoryTest', () {
    test('returnsFreshReloaderForEachAccountReload', () {
      const factory = DesktopAccountCacheReloaderFactory();

      final firstStalker = factory.get(DesktopCacheAccountType.stalkerPortal);
      final secondStalker = factory.get(DesktopCacheAccountType.stalkerPortal);
      final firstXtreme = factory.get(DesktopCacheAccountType.xtremeApi);
      final secondXtreme = factory.get(DesktopCacheAccountType.xtremeApi);
      final firstM3u = factory.get(DesktopCacheAccountType.m3uUrl);
      final secondM3u = factory.get(DesktopCacheAccountType.m3uLocal);

      expect(firstStalker, isNot(same(secondStalker)));
      expect(firstXtreme, isNot(same(secondXtreme)));
      expect(firstM3u, isNot(same(secondM3u)));
      expect(firstStalker.runtimeType, secondStalker.runtimeType);
      expect(firstXtreme.runtimeType, secondXtreme.runtimeType);
      expect(firstM3u.runtimeType, secondM3u.runtimeType);
    });
  });
}
