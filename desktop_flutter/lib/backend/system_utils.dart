typedef DesktopOperatingSystemFlags = ({bool windows, bool linux, bool macOsx});

class DesktopSystemUtils {
  const DesktopSystemUtils._();

  static DesktopOperatingSystemFlags flagsForOsName(String? osName) {
    final normalized = osName?.toLowerCase();
    if (normalized == null) {
      return (windows: false, linux: false, macOsx: false);
    }
    if (normalized.contains('windows')) {
      return (windows: true, linux: false, macOsx: false);
    }
    if (normalized.contains('linux') ||
        normalized.contains('mpe/ix') ||
        normalized.contains('freebsd') ||
        normalized.contains('openbsd') ||
        normalized.contains('irix') ||
        normalized.contains('digital unix') ||
        normalized.contains('unix')) {
      return (windows: false, linux: true, macOsx: false);
    }
    if (normalized.contains('mac os x')) {
      return (windows: false, linux: false, macOsx: true);
    }
    return (windows: false, linux: false, macOsx: false);
  }
}
