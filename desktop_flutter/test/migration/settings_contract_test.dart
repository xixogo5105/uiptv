import 'package:desktop_flutter/backend/settings_contract.dart';
import 'package:test/test.dart';

void main() {
  group('AccountStatusTest', () {
    test('fromValue_parsesEnumIgnoringCase', () {
      expect(AccountStatus.fromValue('active'), AccountStatus.active);
      expect(AccountStatus.fromValue('SUSPENDED'), AccountStatus.suspended);
    });

    test('fromValue_returnsNullForUnknown', () {
      expect(AccountStatus.fromValue('disabled'), isNull);
      expect(AccountStatus.fromValue(''), isNull);
    });

    test('toDisplay_returnsLowerCase', () {
      expect(AccountStatus.active.toDisplay(), 'active');
      expect(AccountStatus.suspended.toDisplay(), 'suspended');
    });
  });

  group('CategoryTypeTest', () {
    test('matchesDisplayNamesIdentifiersAndNulls', () {
      const all = CategoryType.all;
      const uncategorized = CategoryType.uncategorized;
      expect(all.displayName, 'All');
      expect(all.identifier, 'all');
      expect(uncategorized.displayName, 'Uncategorized');
      expect(uncategorized.identifier, 'uncategorized');

      expect(all.matches(' all '), isTrue);
      expect(all.matches('ALL'), isTrue);
      expect(uncategorized.matches('uncategorized'), isTrue);
      expect(all.matches(null), isFalse);
      expect(all.matches('movies'), isFalse);

      expect(CategoryType.fromString('All'), all);
      expect(CategoryType.fromString(' uncategorized '), uncategorized);
      expect(CategoryType.fromString(null), isNull);
      expect(CategoryType.fromString('movies'), isNull);
      expect(CategoryType.isAll('all'), isTrue);
      expect(CategoryType.isAll('uncategorized'), isFalse);
      expect(CategoryType.isUncategorized('Uncategorized'), isTrue);
      expect(CategoryType.isUncategorized('all'), isFalse);
    });
  });

  group('ThemeModeTest', () {
    const light = ThemePreference.light;
    const dark = ThemePreference.dark;
    const system = ThemePreference.system;

    test('persistedValuesAreReadableWords', () {
      expect(light.persistedValue, 'light');
      expect(dark.persistedValue, 'dark');
      expect(system.persistedValue, ThemePreference.systemValue);
    });

    test('fromPersistedReadsTheStoredWords', () {
      expect(ThemePreference.fromPersisted('light'), light);
      expect(ThemePreference.fromPersisted('dark'), dark);
      expect(ThemePreference.fromPersisted('system'), system);
    });

    test('fromPersistedTreatsAnAbsentOrUnknownValueAsLight', () {
      for (final stored in [null, '', '   ', '1', 'unexpected']) {
        expect(ThemePreference.fromPersisted(stored), light, reason: '$stored');
      }
    });

    test('fromPersistedIsCaseAndPaddingTolerant', () {
      expect(ThemePreference.fromPersisted(' SYSTEM '), system);
      expect(ThemePreference.fromPersisted(' Dark '), dark);
    });

    test('nextCyclesLightDarkSystem', () {
      expect(light.next(), dark);
      expect(dark.next(), system);
      expect(system.next(), light);
    });

    test('onlySystemNeedsTheOperatingSystemScheme', () {
      expect(system.isSystem, isTrue);
      expect(light.isSystem, isFalse);
      expect(dark.isSystem, isFalse);
    });

    test('configurationStoresAndResolvesTheSelection', () {
      final configuration = ThemeConfiguration();
      for (final mode in [system, dark, light]) {
        configuration.applyTheme(mode);
        expect(configuration.resolveTheme(), mode);
      }
    });

    test('aNullSelectionIsStoredAsLight', () {
      final configuration = ThemeConfiguration();
      configuration.applyTheme(null);

      expect(configuration.storedTheme, 'light');
      expect(configuration.resolveTheme(), light);
    });

    test('aConfigurationWithoutAStoredValueResolvesToLight', () {
      expect(ThemeConfiguration().resolveTheme(), light);
    });
  });
}
