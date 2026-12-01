import 'package:desktop_flutter/backend/filter_lock_service.dart';
import 'package:test/test.dart';

void main() {
  group('FilterLockServiceTest', () {
    late _ConfigurationStore configurationStore;
    late FilterLockService service;

    setUp(() {
      configurationStore = _ConfigurationStore();
      service = const FilterLockService();
    });

    test('initialPassword_isStoredHashed_andUnlocksWithCorrectPassword', () {
      final configuration = configurationStore.read();
      service.applyInitialPassword(configuration, 'correct horse battery');
      configurationStore.save(configuration);

      final saved = configurationStore.read();
      expect(saved.filterLockHash, isNotNull);
      expect(saved.filterLockHash, isNotEmpty);
      expect(saved.filterLockHash, isNot(contains('correct horse battery')));
      expect(saved.filterLockHash, startsWith('pbkdf2-sha256\$'));
      expect(service.unlockWithPassword('correct horse battery'), isTrue);
      expect(service.isUnlocked, isTrue);
      expect(service.unlockWithPassword('wrong password'), isFalse);
    });

    test(
      'passwordChange_requiresCurrentPassword_andInvalidatesPreviousPassword',
      () {
        final configuration = configurationStore.read();
        service.applyInitialPassword(configuration, 'correct horse battery');
        configurationStore.save(configuration);
        final persisted = configurationStore.read();

        expect(
          () => service.applyPasswordChange(
            persisted,
            'wrong password',
            'new parent lock secret',
          ),
          throwsA(isA<ArgumentError>()),
        );

        service.applyPasswordChange(
          persisted,
          'correct horse battery',
          'new parent lock secret',
        );
        configurationStore.save(persisted);
        service.clearUnlockSession();
        expect(service.unlockWithPassword('correct horse battery'), isFalse);
        expect(service.unlockWithPassword('new parent lock secret'), isTrue);
      },
    );

    test('shortPassword_isRejected', () {
      final configuration = configurationStore.read();
      expect(
        () => service.applyInitialPassword(configuration, 'short'),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'filterLockPasswordTooShort',
          ),
        ),
      );
    });

    test('sixCharacterPassword_isAccepted', () {
      final configuration = configurationStore.read();
      service.applyInitialPassword(configuration, 'secret');
      configurationStore.save(configuration);

      expect(service.unlockWithPassword('secret'), isTrue);
    });

    test('clearPassword_requiresCurrentPassword_andRemovesStoredHash', () {
      final configuration = configurationStore.read();
      service.applyInitialPassword(configuration, 'secret');
      configurationStore.save(configuration);
      final persisted = configurationStore.read();

      expect(
        () => service.clearPassword(persisted, 'wrong'),
        throwsA(isA<ArgumentError>()),
      );
      service.clearPassword(persisted, 'secret');
      configurationStore.save(persisted);

      final saved = configurationStore.read();
      expect(
        saved.filterLockHash == null || saved.filterLockHash!.trim().isEmpty,
        isTrue,
      );
      expect(service.isUnlocked, isTrue);
      expect(service.hasPasswordConfigured, isFalse);
    });

    test('filterLockUnlockDurationDefaultsTo15Minutes', () {
      expect(configurationStore.read().filterLockUnlockDurationMinutes, '15');
    });

    test('filterLockUnlockDurationCanBeSetToCustomValue', () {
      final configuration = configurationStore.read();
      configuration.filterLockUnlockDurationMinutes = '30';
      configurationStore.save(configuration);

      expect(configurationStore.read().filterLockUnlockDurationMinutes, '30');
    });

    test('filterLockUnlockDurationPersistsWithCorrectValues', () {
      final configuration = configurationStore.read();
      configuration.filterLockUnlockDurationMinutes = '60';
      configurationStore.save(configuration);

      expect(configurationStore.read().filterLockUnlockDurationMinutes, '60');
    });
  });
}

class _ConfigurationStore {
  FilterLockConfiguration _row = FilterLockConfiguration();

  FilterLockConfiguration read() => FilterLockConfiguration(
    filterLockHash: _row.filterLockHash,
    filterLockUnlockDurationMinutes: _row.filterLockUnlockDurationMinutes,
  );

  void save(FilterLockConfiguration configuration) {
    _row = FilterLockConfiguration(
      filterLockHash: configuration.filterLockHash,
      filterLockUnlockDurationMinutes:
          configuration.filterLockUnlockDurationMinutes,
    );
  }
}
