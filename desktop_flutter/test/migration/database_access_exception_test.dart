import 'package:desktop_flutter/backend/database_access_exception.dart';
import 'package:test/test.dart';

void main() {
  group('LowLevelCoverageTest', () {
    test('databaseAccessException_preservesMessageAndCause', () {
      const withoutCause = DatabaseAccessException('plain');
      final cause = StateError('boom');
      final withCause = DatabaseAccessException('wrapped', cause);

      expect(withoutCause.message, 'plain');
      expect(withCause.message, 'wrapped');
      expect(withCause.cause, same(cause));
    });
  });
}
