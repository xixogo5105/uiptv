import 'package:desktop_flutter/backend/published_m3u_selection.dart';
import 'package:test/test.dart';

void main() {
  test('constructorsAndLombokAccessorsWork', () {
    const PublishedM3uSelection empty = (accountId: null, dbId: null);
    expect(empty.accountId, isNull);
    expect(empty.dbId, isNull);

    const PublishedM3uSelection selection = (
      accountId: 'account-1',
      dbId: 'db-1',
    );
    const PublishedM3uSelection matching = (
      accountId: 'account-1',
      dbId: 'db-1',
    );

    expect(selection.accountId, 'account-1');
    expect(selection.dbId, 'db-1');
    expect(selection, matching);
    expect(selection.hashCode, matching.hashCode);
    expect(selection, isNot(empty));
  });
}
