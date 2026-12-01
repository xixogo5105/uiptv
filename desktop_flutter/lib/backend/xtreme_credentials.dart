import 'dart:convert';

typedef XtremeCredential = ({String username, String password, bool isDefault});

/// Handles the stored credential list for a grouped Xtream account.
class XtremeCredentials {
  const XtremeCredentials();

  List<XtremeCredential> parse(String json) {
    if (json.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(json.trim());
      if (decoded is! List) return [];
      final entries = <XtremeCredential>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final username = (item['username']?.toString() ?? '').trim();
        final password = item['password']?.toString() ?? '';
        if (username.isEmpty || password.trim().isEmpty) continue;
        entries.add((
          username: username,
          password: password,
          isDefault: item['default'] == true,
        ));
      }
      return normalize(entries);
    } catch (_) {
      return [];
    }
  }

  XtremeCredential? resolveDefault(List<XtremeCredential> entries) {
    if (entries.isEmpty) return null;
    for (final entry in entries) {
      if (entry.isDefault) return entry;
    }
    return entries.first;
  }

  List<XtremeCredential> normalize(
    List<XtremeCredential> entries, {
    String? defaultUsername,
  }) {
    if (entries.isEmpty) return [];
    final unique = <String, XtremeCredential>{};
    for (final entry in entries) {
      final username = entry.username.trim();
      if (username.isEmpty || entry.password.trim().isEmpty) continue;
      final key = '$username\u0000${entry.password}';
      unique.putIfAbsent(
        key,
        () => (
          username: username,
          password: entry.password,
          isDefault: entry.isDefault,
        ),
      );
    }
    if (unique.isEmpty) return [];
    final values = unique.values.toList();
    final normalizedDefaultUsername = defaultUsername?.trim();
    var defaultFound = false;
    final withDefault = <XtremeCredential>[];
    for (final entry in values) {
      final isDefault =
          !defaultFound &&
          (normalizedDefaultUsername?.isNotEmpty == true
              ? entry.username == normalizedDefaultUsername
              : entry.isDefault);
      if (isDefault) defaultFound = true;
      withDefault.add((
        username: entry.username,
        password: entry.password,
        isDefault: isDefault,
      ));
    }
    if (!defaultFound) {
      final first = withDefault.first;
      withDefault[0] = (
        username: first.username,
        password: first.password,
        isDefault: true,
      );
    }
    return withDefault;
  }

  String toJson(List<XtremeCredential> entries) {
    if (entries.isEmpty) return '';
    final normalized = normalize(entries);
    return jsonEncode([
      for (final entry in normalized)
        {
          'username': entry.username,
          'password': entry.password,
          if (entry.isDefault) 'default': true,
        },
    ]);
  }
}
