import 'package:desktop_flutter/backend/account_media_context.dart';
import 'package:desktop_flutter/backend/xtreme_account_parser.dart';
import 'package:desktop_flutter/backend/xtreme_credentials.dart';
import 'package:test/test.dart';

void main() {
  const credentials = XtremeCredentials();

  group('XtremeParserTest', () {
    test('testParseAndGroupAccountsByCredentials', () {
      const text = '''
http://example.test:8080
User : userA
Pass : passA

http://example.test:8080
User : userB
Pass : passB
''';
      final store = <String, Account>{};
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) => store[account.accountName] = account,
      );

      final created = parser.parseAndSave(
        text,
        groupAccounts: true,
        replaceExisting: false,
      );

      expect(store, hasLength(1));
      expect(created, hasLength(1));
      final grouped = store.values.single;
      final entries = credentials.parse(
        grouped.providerSettings['xtremeCredentialsJson']! as String,
      );
      expect(entries, hasLength(2));
      final defaultEntry = credentials.resolveDefault(entries);
      expect(defaultEntry, isNotNull);
      expect(defaultEntry!.username, grouped.providerSettings['username']);
      expect(defaultEntry.password, grouped.providerSettings['password']);
    });

    test(
      'groupedImportReturnsAnExistingAccountWhenItsCredentialsAreUpdated',
      () {
        const text = '''
http://apk4k.org:80
Username : newUser
Password : newPass
''';
        final existing = Account(
          accountName: 'apk4k.org',
          dbId: null,
          token: null,
          portalUrl: 'http://apk4k.org:80',
          action: AccountAction.itv,
          cacheEnabled: true,
          providerSettings: {
            'type': 'XTREME_API',
            'username': 'oldUser',
            'password': 'oldPass',
          },
        );
        final store = <String, Account>{existing.accountName: existing};
        final saved = <Account>[];
        final parser = XtremeAccountParser(
          findAccount: (name) => store[name],
          saveAccount: (account) {
            store[account.accountName] = account;
            saved.add(account);
          },
        );

        final result = parser.parseAndSave(
          text,
          groupAccounts: true,
          replaceExisting: false,
        );

        expect(result, hasLength(1));
        expect(saved, hasLength(1));
        expect(result.single.portalUrl, 'http://apk4k.org:80');
        expect(
          credentials.parse(
            result.single.providerSettings['xtremeCredentialsJson']! as String,
          ),
          hasLength(2),
        );
      },
    );

    test('groupedImportAcceptsMarkdownLinkedPortalUrlsWithPorts', () {
      const text = '''
[http://apk4k.org:80](http://apk4k.org:80)
Username : testUserA
Password : testPassA

[http://apk4k.org:80](http://apk4k.org:80)
Username : testUserB
Password : testPassB
''';
      final store = <String, Account>{};
      final saved = <Account>[];
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) {
          store[account.accountName] = account;
          saved.add(account);
        },
      );

      final result = parser.parseAndSave(
        text,
        groupAccounts: true,
        replaceExisting: false,
      );

      expect(result, hasLength(1));
      expect(saved, hasLength(1));
      expect(result.single.accountName, 'apk4k.org');
      expect(result.single.portalUrl, 'http://apk4k.org:80');
      expect(
        credentials.parse(
          result.single.providerSettings['xtremeCredentialsJson']! as String,
        ),
        hasLength(2),
      );
    });

    test('testParseWithoutGroupingCreatesSeparateAccounts', () {
      const text = '''
http://example.test:8080
User : userA
Pass : passA

http://example.test:8080
User : userB
Pass : passB
''';
      final store = <String, Account>{};
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) => store[account.accountName] = account,
      );

      final created = parser.parseAndSave(
        text,
        groupAccounts: false,
        replaceExisting: false,
      );

      expect(store, hasLength(2));
      expect(created, hasLength(2));
    });

    test('testParseWithoutGroupingUsesBaseNameThenParenthesizedSuffixes', () {
      const text = '''
http://example.test:8080
User : userA
Pass : passA

http://example.test:8080
User : userB
Pass : passB
''';
      final store = <String, Account>{};
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) => store[account.accountName] = account,
      );

      parser.parseAndSave(text, groupAccounts: false, replaceExisting: false);

      expect(store.containsKey('example.test'), isTrue);
      expect(store.containsKey('example.test(2)'), isTrue);
      expect(store.containsKey('example.test(1)'), isFalse);
    });

    test('singleUngroupedAccountUsesBaseNameWithoutSuffix', () {
      const text = '''
http://single.example.test:8080
User : userA
Pass : passA
''';
      final store = <String, Account>{};
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) => store[account.accountName] = account,
      );

      final created = parser.parseAndSave(
        text,
        groupAccounts: false,
        replaceExisting: false,
      );

      expect(created, hasLength(1));
      expect(created.single.accountName, 'single.example.test');
    });

    test(
      'parseAndSave_parsesLabeledAndUnlabeledBlocks_andSkipsInvalidOnes',
      () {
        const text = '''
http://alpha.example:8080 userA passA

https://beta.example:9443 Username: userB Password: passB

this block has no url
userC passC

http://gamma.example:8080 User: lonelyUser
''';
        final saved = <Account>[];
        final parser = XtremeAccountParser(
          findAccount: (_) => null,
          saveAccount: saved.add,
        );

        final parsed = parser.parseAndSave(
          text,
          groupAccounts: false,
          replaceExisting: false,
        );

        expect(parsed, hasLength(2));
        expect(saved, hasLength(2));
        expect(parsed[0].providerSettings['username'], 'userA');
        expect(parsed[0].providerSettings['password'], 'passA');
        expect(parsed[1].providerSettings['username'], 'userB');
        expect(parsed[1].providerSettings['password'], 'passB');
        expect(
          parsed.map((account) => account.providerSettings['type']),
          everyElement('XTREME_API'),
        );
      },
    );

    test('parseAndSave_completesMissingCredentialFromUnlabeledTokens_andStripsSingleCharacterNoise', () {
      const text = '''
http://delta.example:8080 user=deltaUser deltaPass x

http://epsilon.example:8080 epsilonUser pass=epsilonPass y

http://zeta.example:8080 \u0007 user=zetaUser pw=zetaPass
''';
      final parser = XtremeAccountParser(
        findAccount: (_) => null,
        saveAccount: (_) {},
      );

      final parsed = parser.parseAndSave(
        text,
        groupAccounts: false,
        replaceExisting: false,
      );

      expect(parsed, hasLength(3));
      expect(parsed[0].providerSettings['username'], 'deltaUser');
      expect(parsed[0].providerSettings['password'], 'deltaPass');
      expect(parsed[1].providerSettings['username'], 'epsilonUser');
      expect(parsed[1].providerSettings['password'], 'epsilonPass');
      expect(parsed[2].providerSettings['username'], 'zetaUser');
      expect(parsed[2].providerSettings['password'], 'zetaPass');
    });
  });

  test('testParseMultipleAccountsSameUrlWithoutDatabase', () {
    const text = '''
http://192.168.1.100:2095
User : LoremUser01
Pass : IpsumPass01

http://192.168.1.100:2095
User : DolorUser02
Pass : SitPass02

http://192.168.1.100:2095
User : AmetUser03
Pass : ConsPass03

http://192.168.2.50:2095
User : ConsecUser04
Pass : Tetur04

http://192.168.2.50:2095
User : AdipiscingUser05
Pass : ElitPass05

http://192.168.3.200:8080
User : ElitrUser06
Pass : SedPass06

http://192.168.3.200:8080
User : SedUser07
Pass : DiamPass07

http://192.168.3.200:8080
User : DiamUser08
Pass : VoluptPass08

http://192.168.4.75:3000
User : VoluptUser09
Pass : AtumPass09
''';
    final parser = XtremeAccountParser(
      findAccount: (_) => null,
      saveAccount: (_) {},
    );
    final parsed = parser.parseAndSave(
      text,
      groupAccounts: false,
      replaceExisting: false,
    );

    expect(parsed, hasLength(9));
    expect(parsed.map((account) => account.portalUrl).toSet(), hasLength(4));
    expect(
      parsed.any(
        (account) =>
            account.providerSettings['username'] == 'LoremUser01' &&
            account.providerSettings['password'] == 'IpsumPass01',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (account) =>
            account.providerSettings['username'] == 'DolorUser02' &&
            account.providerSettings['password'] == 'SitPass02',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (account) =>
            account.providerSettings['username'] == 'AmetUser03' &&
            account.providerSettings['password'] == 'ConsPass03',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (account) =>
            account.providerSettings['username'] == 'VoluptUser09' &&
            account.providerSettings['password'] == 'AtumPass09',
      ),
      isTrue,
    );
  });

  test('testParseMultipleAccountsWithDifferentUrls', () {
    const text = '''
http://192.168.1.100:2095
User : TestUser1
Pass : TestPass1

http://192.168.2.50:3000
User : TestUser2
Pass : TestPass2

http://192.168.3.200:8080
User : TestUser3
Pass : TestPass3
''';
    final parser = XtremeAccountParser(
      findAccount: (_) => null,
      saveAccount: (_) {},
    );
    final parsed = parser.parseAndSave(
      text,
      groupAccounts: false,
      replaceExisting: false,
    );

    expect(parsed, hasLength(3));
    expect(
      parsed.any(
        (a) =>
            a.portalUrl.contains('192.168.1.100') &&
            a.providerSettings['username'] == 'TestUser1' &&
            a.providerSettings['password'] == 'TestPass1',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (a) =>
            a.portalUrl.contains('192.168.2.50') &&
            a.providerSettings['username'] == 'TestUser2' &&
            a.providerSettings['password'] == 'TestPass2',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (a) =>
            a.portalUrl.contains('192.168.3.200') &&
            a.providerSettings['username'] == 'TestUser3' &&
            a.providerSettings['password'] == 'TestPass3',
      ),
      isTrue,
    );
  });

  test('testParseAccountsWithVariousCredentialFormats', () {
    const text = '''
http://192.168.1.100:2095 username=User1 password=Pass1

http://192.168.2.50:3000 user=User2 pass=Pass2

http://192.168.3.200:8080 u=User3 pw=Pass3
''';
    final parser = XtremeAccountParser(
      findAccount: (_) => null,
      saveAccount: (_) {},
    );
    final parsed = parser.parseAndSave(
      text,
      groupAccounts: false,
      replaceExisting: false,
    );

    expect(parsed, hasLength(3));
    expect(
      parsed.any(
        (a) =>
            a.providerSettings['username'] == 'User1' &&
            a.providerSettings['password'] == 'Pass1',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (a) =>
            a.providerSettings['username'] == 'User2' &&
            a.providerSettings['password'] == 'Pass2',
      ),
      isTrue,
    );
    expect(
      parsed.any(
        (a) =>
            a.providerSettings['username'] == 'User3' &&
            a.providerSettings['password'] == 'Pass3',
      ),
      isTrue,
    );
  });

  test('testUrlExtraction', () {
    const text = '''
http://192.168.1.100:2095
User: TestUser
Pass: TestPass

https://192.168.2.50:3000/path
Username: AnotherUser
Password: AnotherPass
''';
    final parser = XtremeAccountParser(
      findAccount: (_) => null,
      saveAccount: (_) {},
    );
    final parsed = parser.parseAndSave(
      text,
      groupAccounts: false,
      replaceExisting: false,
    );

    expect(parsed, hasLength(2));
    expect(
      parsed.any((a) => a.portalUrl == 'http://192.168.1.100:2095'),
      isTrue,
    );
    expect(
      parsed.any((a) => a.portalUrl == 'https://192.168.2.50:3000/path'),
      isTrue,
    );
  });

  test('testFileParsingFromSyntheticFixture_replacesAbsentJavaResource', () {
    final fixture = List.generate(
      9,
      (index) =>
          '''
http://fixture-${index % 4}.example:${2000 + index}
Username: fixtureUser$index
Password: fixturePass$index
''',
    ).join('\n');
    final parser = XtremeAccountParser(
      findAccount: (_) => null,
      saveAccount: (_) {},
    );
    final parsed = parser.parseAndSave(
      fixture,
      groupAccounts: false,
      replaceExisting: false,
    );

    expect(parsed, hasLength(9));
    for (final account in parsed) {
      expect(account.portalUrl, isNotEmpty);
      expect(account.providerSettings['username'], isNotNull);
      expect(account.providerSettings['password'], isNotNull);
    }
  });

  test(
    'groupedImportPersistsPlainPortalUrlsWithPortAndColonLabeledCredentials',
    () {
      const text = '''
http://apk4k.org:80

Username : testUserA

Password : testPassA


http://apk4k.org:80

Username : testUserB

Password : testPassB
''';
      final store = <String, Account>{};
      final parser = XtremeAccountParser(
        findAccount: (name) => store[name],
        saveAccount: (account) => store[account.accountName] = account,
      );
      final result = parser.parseAndSave(
        text,
        groupAccounts: true,
        replaceExisting: false,
      );

      expect(result, hasLength(1));
      final saved = store['apk4k.org'];
      expect(saved, isNotNull);
      expect(saved!.portalUrl, 'http://apk4k.org:80');
      expect(
        credentials.parse(
          saved.providerSettings['xtremeCredentialsJson']! as String,
        ),
        hasLength(2),
      );
    },
  );
}
