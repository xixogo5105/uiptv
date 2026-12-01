enum DesktopCacheAccountType { stalkerPortal, xtremeApi, m3uUrl, m3uLocal }

abstract class DesktopAccountCacheReloader {}

class StalkerPortalCacheReloader implements DesktopAccountCacheReloader {}

class XtremeApiCacheReloader implements DesktopAccountCacheReloader {}

class M3uCacheReloader implements DesktopAccountCacheReloader {}

class DesktopAccountCacheReloaderFactory {
  const DesktopAccountCacheReloaderFactory();

  DesktopAccountCacheReloader get(DesktopCacheAccountType accountType) =>
      switch (accountType) {
        DesktopCacheAccountType.stalkerPortal => StalkerPortalCacheReloader(),
        DesktopCacheAccountType.xtremeApi => XtremeApiCacheReloader(),
        DesktopCacheAccountType.m3uUrl || DesktopCacheAccountType.m3uLocal =>
          M3uCacheReloader(),
      };
}
