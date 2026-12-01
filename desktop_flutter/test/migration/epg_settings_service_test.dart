import 'package:desktop_flutter/backend/epg_settings_service.dart';
import 'package:test/test.dart';

void main() {
  test(
    'EpgSettingsApplicationService enableSwitchPersistsAndCanBeDisabled',
    () {
      var persistedEnabled = false;
      final service = EpgSettingsService(
        writeEnabled: (enabled) => persistedEnabled = enabled,
      );

      service.setEnabled(true);
      expect(persistedEnabled, isTrue);

      service.setEnabled(false);
      expect(persistedEnabled, isFalse);
    },
  );
}
