import 'sqlite_database.dart';

/// Narrow persistence boundary for the parental filter lock.
/// The password hash is never included in API response maps.
class SqliteFilterLockStore {
  const SqliteFilterLockStore({required this.database});

  final SqliteDatabase database;

  Map<String, Object?> read() {
    final rows = database.query(
      'SELECT filterLockHash, filterLockUnlockDurationMinutes, '
      'filterCategoriesList, filterChannelsList, pauseFiltering '
      'FROM Configuration ORDER BY id LIMIT 1',
    );
    if (rows.isEmpty) return const {};
    return rows.single;
  }

  void saveHash(String hash) => _save({'filterLockHash': hash});

  void saveFilters({
    required String categories,
    required String channels,
    required bool pauseFiltering,
  }) => _save({
    'filterCategoriesList': categories,
    'filterChannelsList': channels,
    'pauseFiltering': pauseFiltering ? '1' : '0',
  });

  void _save(Map<String, Object?> values) {
    database.transaction(() {
      final rows = database.query(
        'SELECT id FROM Configuration ORDER BY id LIMIT 1',
      );
      if (rows.isEmpty) {
        final columns = values.keys.toList(growable: false);
        database.execute(
          'INSERT INTO Configuration (id, ${columns.join(', ')}) '
          'VALUES (1, ${List.filled(columns.length, '?').join(', ')})',
          values.values.toList(growable: false),
        );
      } else {
        final columns = values.keys.toList(growable: false);
        database.execute(
          'UPDATE Configuration SET '
          '${columns.map((column) => '$column = ?').join(', ')} WHERE id = ?',
          [...values.values, rows.single['id']],
        );
      }
    });
  }
}
