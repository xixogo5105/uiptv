import 'package:desktop_flutter/backend/system_utils.dart';
import 'package:test/test.dart';

void main() {
  group('SystemUtilsTest', () {
    test('detectsWindowsLinuxMacAndUnknownOsNames', () {
      void expectFlags(String? osName, bool windows, bool linux, bool mac) {
        final flags = DesktopSystemUtils.flagsForOsName(osName);
        expect(flags.windows, windows);
        expect(flags.linux, linux);
        expect(flags.macOsx, mac);
      }

      expectFlags('Windows 11', true, false, false);
      expectFlags('Linux', false, true, false);
      expectFlags('FreeBSD', false, true, false);
      expectFlags('MPE/iX', false, true, false);
      expectFlags('Mac OS X', false, false, true);
      expectFlags('Solaris', false, false, false);
      expectFlags('HP-UX', false, false, false);
      expectFlags(null, false, false, false);
    });
  });
}
