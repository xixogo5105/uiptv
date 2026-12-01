enum AccountStatus {
  active,
  suspended;

  static AccountStatus? fromValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    return switch (normalized) {
      'active' => AccountStatus.active,
      'suspended' => AccountStatus.suspended,
      _ => null,
    };
  }

  String toDisplay() => name;
}

enum CategoryType {
  all,
  uncategorized;

  String get displayName => switch (this) {
    CategoryType.all => 'All',
    CategoryType.uncategorized => 'Uncategorized',
  };

  String get identifier => switch (this) {
    CategoryType.all => 'all',
    CategoryType.uncategorized => 'uncategorized',
  };

  bool matches(String? input) {
    final normalized = input?.trim();
    return normalized != null &&
        (displayName.toLowerCase() == normalized.toLowerCase() ||
            identifier.toLowerCase() == normalized.toLowerCase());
  }

  static CategoryType? fromString(String? input) {
    for (final type in CategoryType.values) {
      if (type.matches(input)) return type;
    }
    return null;
  }

  static bool isAll(String? input) => CategoryType.all.matches(input);

  static bool isUncategorized(String? input) =>
      CategoryType.uncategorized.matches(input);
}

enum ThemePreference {
  light,
  dark,
  system;

  static const systemValue = 'system';

  String get persistedValue => switch (this) {
    ThemePreference.light => 'light',
    ThemePreference.dark => 'dark',
    ThemePreference.system => systemValue,
  };

  static ThemePreference fromPersisted(String? input) {
    final value = input?.trim().toLowerCase();
    return switch (value) {
      'dark' => ThemePreference.dark,
      systemValue => ThemePreference.system,
      _ => ThemePreference.light,
    };
  }

  ThemePreference next() => switch (this) {
    ThemePreference.light => ThemePreference.dark,
    ThemePreference.dark => ThemePreference.system,
    ThemePreference.system => ThemePreference.light,
  };

  bool get isSystem => this == ThemePreference.system;
}

class ThemeConfiguration {
  String? _storedTheme;

  String? get storedTheme =>
      _storedTheme;

  void applyTheme(ThemePreference? mode) {
    _storedTheme = (mode ?? ThemePreference.light).persistedValue;
  }

  ThemePreference resolveTheme() => ThemePreference.fromPersisted(_storedTheme);
}
