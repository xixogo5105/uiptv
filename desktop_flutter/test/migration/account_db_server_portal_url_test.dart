import 'package:desktop_flutter/backend/account_db_repository.dart';
import 'package:test/test.dart';

void main() {
  const repository = AccountDbRepository();

  test('AccountDbServerPortalUrlTest saveServerPortalUrl_updatesOnlyThatColumn_andLeavesOtherFieldsIntact', () {
    repository.save(
      _account('portal-url-single', 'user-original', 'pass-original'),
    );
    final persisted = repository.getByName('portal-url-single')!;

    repository.saveServerPortalUrl(
      persisted.copyWith(serverPortalUrl: 'http://portal.example/load.php'),
    );

    final reloaded = repository.getById(persisted.databaseId)!;
    expect(reloaded.serverPortalUrl, 'http://portal.example/load.php');
    expect(reloaded.username, 'user-original');
    expect(reloaded.password, 'pass-original');
    expect(reloaded.url, 'http://example.com/');
    expect(reloaded.macAddress, '00:11:22:33:44:55');
  });

  test('AccountDbServerPortalUrlTest saveServerPortalUrl_doesNotClobberConcurrentEdits_madeAfterTheAccountWasLoaded', () {
    repository.save(
      _account('portal-url-stale', 'user-original', 'pass-original'),
    );
    final staleCopy = repository.getByName('portal-url-stale')!;

    final concurrentEdit = repository
        .getById(staleCopy.databaseId)!
        .copyWith(
          username: 'user-edited-concurrently',
          url: 'http://edited.example/',
        );
    repository.save(concurrentEdit);

    repository.saveServerPortalUrl(
      staleCopy.copyWith(serverPortalUrl: 'http://portal.example/load.php'),
    );

    final reloaded = repository.getById(staleCopy.databaseId)!;
    expect(reloaded.serverPortalUrl, 'http://portal.example/load.php');
    expect(
      reloaded.username,
      'user-edited-concurrently',
      reason:
          'Persisting the endpoint must not revert a concurrent username edit',
    );
    expect(
      reloaded.url,
      'http://edited.example/',
      reason: 'Persisting the endpoint must not revert a concurrent URL edit',
    );
  });

  test('AccountDbServerPortalUrlTest saveServerPortalUrl_isNoOp_whenAccountIsNullOrHasNoDbId', () {
    final noDatabaseId = _account(
      'portal-url-no-id',
      'u',
      'p',
    ).copyWith(databaseId: '');

    expect(() => repository.saveServerPortalUrl(null), returnsNormally);
    expect(() => repository.saveServerPortalUrl(noDatabaseId), returnsNormally);
  });
}

PersistedAccountRow _account(String name, String username, String password) =>
    PersistedAccountRow(
      databaseId: 'local-$name',
      accountName: name,
      username: username,
      password: password,
      url: 'http://example.com/',
      macAddress: '00:11:22:33:44:55',
      serverPortalUrl: '',
    );
