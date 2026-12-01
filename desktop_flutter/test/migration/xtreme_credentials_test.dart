import 'package:desktop_flutter/backend/xtreme_credentials.dart';
import 'package:test/test.dart';

void main() {
  const credentials = XtremeCredentials();

  test('parseAndResolveDefaultEntry', () {
    final entries = credentials.parse('''
[
  {"username":"user1","password":"pass1","default":true},
  {"username":"user2","password":"pass2"}
]
''');

    expect(entries, hasLength(2));
    final selected = credentials.resolveDefault(entries);
    expect(selected, isNotNull);
    expect(selected?.username, 'user1');
    expect(selected?.password, 'pass1');
  });

  test('normalizeAppliesDefaultUsernameWhenProvided', () {
    final entries = <XtremeCredential>[
      (username: 'alpha', password: 'p1', isDefault: false),
      (username: 'beta', password: 'p2', isDefault: false),
    ];

    final normalized = credentials.normalize(entries, defaultUsername: 'beta');
    final selected = credentials.resolveDefault(normalized);

    expect(selected, isNotNull);
    expect(selected?.username, 'beta');
  });

  test('toJsonKeepsSingleDefault', () {
    const entries = <XtremeCredential>[
      (username: 'first', password: 'p1', isDefault: false),
      (username: 'second', password: 'p2', isDefault: false),
    ];

    final encoded = credentials.toJson(entries);
    final selected = credentials.resolveDefault(credentials.parse(encoded));

    expect(selected, isNotNull);
    expect(selected?.username.trim(), isNotEmpty);
  });
}
