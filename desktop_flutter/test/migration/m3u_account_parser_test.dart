import 'dart:io';

import 'package:desktop_flutter/backend/m3u_account_parser.dart';
import 'package:test/test.dart';

void main() {
  const parser = M3uAccountParser();
  const m3u = 'M3U8_URL';
  const xtreme = 'XTREME_API';
  const plainSources = [
    'http://lorem.example.com:8080/playlist.m3u8',
    'http://ipsum.example.com:8080/playlist.m3u8',
    'http://dolor.example.com:8080/playlist.m3u8',
  ];
  const credentialSources = '''
http://cdn.lorem.test:8080/get.php?username=loremuser&password=lorempass&type=m3u_plus&output=ts
http://cdn.ipsum.test:8080/get.php?username=ipsumuser&password=ipsumpass&type=m3u_plus&output=ts
http://cdn.dolor.test:8080/get.php?username=doloruser&password=dolorpass&type=m3u_plus&output=ts
''';

  test('testParseSimpleM3uUrls', () {
    final accounts = parser.parse(
      plainSources.join('\n'),
      convertM3uToXtreme: false,
    );

    expect(accounts, hasLength(3));
    expect(accounts.map((account) => account.type), everyElement(m3u));
    for (final host in ['lorem.example.com', 'ipsum.example.com']) {
      expect(
        accounts.any((account) => account.url.contains(host)),
        isTrue,
        reason: host,
      );
    }
  });

  test('testParseM3uUrlsWithCredentials', () {
    final accounts = parser.parse(credentialSources, convertM3uToXtreme: false);

    expect(accounts, hasLength(3));
    expect(accounts.map((account) => account.type), everyElement(m3u));
    expect(
      accounts.any(
        (account) =>
            account.url.contains('username=loremuser') &&
            account.url.contains('password=lorempass'),
      ),
      isTrue,
    );
  });

  test('testConvertM3uToXtremeAccounts', () {
    final accounts = parser.parse(credentialSources, convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    expect(accounts.map((account) => account.type), everyElement(xtreme));
    for (final account in accounts) {
      expect(account.username, isNotNull);
      expect(account.password, isNotNull);
      expect(
        account.url.endsWith('/get.php') || !account.url.contains('?'),
        isTrue,
        reason: 'Converted account should use the base URL',
      );
    }
    expect(
      accounts.map((account) => (account.username, account.password)),
      containsAll([
        ('loremuser', 'lorempass'),
        ('ipsumuser', 'ipsumpass'),
        ('doloruser', 'dolorpass'),
      ]),
    );
  });

  test('testParseMixedM3uUrls', () {
    final accounts = parser.parse('''
http://simple.example.com:8080/playlist.m3u8
http://cdn.lorem.test:8080/get.php?username=loremuser&password=lorempass&type=m3u_plus&output=ts
http://another.example.com:8080/playlist.m3u8
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    expect(accounts.where((account) => account.type == m3u), hasLength(2));
    final converted = accounts.where((account) => account.type == xtreme);
    expect(converted, hasLength(1));
    expect(converted.single.username, 'loremuser');
    expect(converted.single.password, 'lorempass');
  });

  test('testParseMultipleM3uUrlsOnSameLine', () {
    final accounts = parser.parse(
      plainSources.join(' '),
      convertM3uToXtreme: false,
    );

    expect(accounts, hasLength(3));
    for (final host in [
      'lorem.example.com',
      'ipsum.example.com',
      'dolor.example.com',
    ]) {
      expect(
        accounts.any((account) => account.url.contains(host)),
        isTrue,
        reason: host,
      );
    }
  });

  test('testParseM3uUrlsWithVariousParameters', () {
    final accounts = parser.parse('''
http://cdn.lorem.test:8080/get.php?username=loremuser&password=lorempass&output=ts&type=m3u_plus
http://cdn.ipsum.test:8080/get.php?username=ipsumuser&password=ipsumpass&output=m3u&type=m3u_plus&format=json
http://cdn.dolor.test:8080/get.php?type=m3u_plus&username=doloruser&password=dolorpass
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    expect(accounts.map((account) => account.type), everyElement(xtreme));
    for (final account in accounts) {
      expect(account.username, allOf(isNotNull, isNotEmpty));
      expect(account.password, allOf(isNotNull, isNotEmpty));
    }
  });

  test('testParseM3uUrlsWithSpecialCharactersInCredentials', () {
    final accounts = parser.parse('''
http://cdn.lorem.test:8080/get.php?username=lorem.user.123&password=pass%40word123
http://cdn.ipsum.test:8080/get.php?username=ipsum_user_456&password=pass%23word456
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(2));
    for (final account in accounts) {
      expect(account.username, isNotNull);
      expect(account.password, isNotNull);
    }
  });

  test('testM3uUrlsWithoutCredentialsNotConverted', () {
    final accounts = parser.parse('''
http://simple.example.com:8080/playlist.m3u8
http://another.example.com:8080/get.php?type=m3u_plus&output=ts
http://third.example.com:8080/playlist.m3u8
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    expect(accounts.map((account) => account.type), everyElement(m3u));
  });

  test('testParseM3uUrlsWithHttps', () {
    final accounts = parser.parse('''
https://cdn.lorem.test:8080/get.php?username=loremuser&password=lorempass
https://cdn.ipsum.test:8080/playlist.m3u8
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(2));
    expect(
      accounts.map((account) => account.url),
      everyElement(startsWith('https://')),
    );
  });

  test('testParseM3uUrlsWithCustomPorts', () {
    final accounts = parser.parse('''
http://cdn.lorem.test:8080/get.php?username=loremuser&password=lorempass
http://cdn.ipsum.test:9090/get.php?username=ipsumuser&password=ipsumpass
http://cdn.dolor.test:3000/get.php?username=doloruser&password=dolorpass
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    for (final port in [8080, 9090, 3000]) {
      expect(
        accounts.any((account) => account.url.contains(':$port')),
        isTrue,
        reason: 'Port $port should be preserved',
      );
    }
  });

  test('testConvertedXtremeAccountsHaveCorrectNames', () {
    final accounts = parser.parse('''
http://cdn.lorem.test:8080/get.php?username=user1&password=pass1
http://cdn.ipsum.test:8080/get.php?username=user2&password=pass2
http://cdn.dolor.test:8080/get.php?username=user3&password=pass3
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(3));
    for (final name in ['lorem', 'ipsum', 'dolor']) {
      expect(
        accounts.any((account) => account.accountName.contains(name)),
        isTrue,
        reason: name,
      );
    }
  });

  test('convertedAccountsRemainSeparateWhenGroupingIsDisabled', () {
    final accounts = parser.parse('''
http://provider.example:8080/get.php?username=first&password=one&type=m3u_plus
http://provider.example:8080/get.php?username=second&password=two&type=m3u_plus
''', convertM3uToXtreme: true);

    expect(accounts, hasLength(2));
    expect(accounts.map((account) => account.accountName), [
      'provider.example',
      'provider.example(2)',
    ]);
    expect(accounts.map((account) => (account.username, account.password)), [
      ('first', 'one'),
      ('second', 'two'),
    ]);
  });

  test('singleRemotePlaylistUsesBaseNameWithoutSuffix', () {
    final accounts = parser.parse(
      'http://single-provider.example:8080/playlist.m3u8',
      convertM3uToXtreme: false,
    );

    expect(accounts, hasLength(1));
    expect(accounts.single.accountName, 'single-provider.example');
    expect(accounts.single.type, m3u);
  });

  test('convertedAccountsWithTheSameEndpointCanBeGrouped', () {
    final accounts = parser.parse(
      '''
http://provider.example:8080/get.php?username=first&password=one&type=m3u_plus
http://provider.example:8080/get.php?username=second&password=two&type=m3u_plus
http://other-provider.example:8080/get.php?username=third&password=three&type=m3u_plus
''',
      convertM3uToXtreme: true,
      groupConvertedXtremeAccounts: true,
    );

    expect(accounts, hasLength(2));
    final grouped = accounts.singleWhere(
      (account) => account.url == 'http://provider.example:8080/',
    );
    expect(grouped.credentials, hasLength(2));
    expect(
      grouped.credentials
          .map((credential) => (credential.username, credential.password))
          .toSet(),
      {('first', 'one'), ('second', 'two')},
    );
  });

  test('invalidFileUrlsAreSkippedBeforeNamingValidAccounts', () async {
    final directory = await Directory.systemTemp.createTemp(
      'invalid-playlists-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final unsupported = File('${directory.path}/playlist.txt');
    await unsupported.create();
    final missing = Uri.file('${directory.path}/missing.m3u8').toString();

    final accounts = await parser.importSources([
      missing,
      Uri.file(unsupported.path).toString(),
      'http://valid.example/playlist.m3u8',
    ], convertM3uToXtreme: false);

    expect(accounts, hasLength(1));
    expect(accounts.single.accountName, 'valid.example');
    expect(accounts.single.type, m3u);
  });

  test('localPlaylistPathImportsAsLocalAccountAndUsesItsFilename', () async {
    final directory = await Directory.systemTemp.createTemp('local-playlist-');
    addTearDown(() => directory.delete(recursive: true));
    final playlist = File('${directory.path}/playlist.m3u8');
    await playlist.writeAsString('#EXTM3U\n');

    final accounts = await parser.importSources([
      playlist.path,
    ], convertM3uToXtreme: false);

    expect(accounts, hasLength(1));
    expect(accounts.single.accountName, 'playlist.m3u8');
    expect(accounts.single.type, 'M3U8_LOCAL');
    expect(accounts.single.m3u8Path, playlist.absolute.path);
    expect(accounts.single.url, '');
  });

  test('fileUrlImportsAsLocalPlaylist', () async {
    final directory = await Directory.systemTemp.createTemp('local-file-url-');
    addTearDown(() => directory.delete(recursive: true));
    final playlist = File('${directory.path}/playlist.m3u');
    await playlist.writeAsString('#EXTM3U\n');

    final accounts = await parser.importSources([
      playlist.uri.toString(),
    ], convertM3uToXtreme: false);

    expect(accounts, hasLength(1));
    expect(accounts.single.type, 'M3U8_LOCAL');
    expect(accounts.single.m3u8Path, playlist.absolute.path);
  });
}
