import 'sqlite_database.dart';

/// Durable bookmark-category operations shared by the Shelf gateway and app.
class SqliteBookmarkCategoryStore {
  const SqliteBookmarkCategoryStore({required this.database});

  final SqliteDatabase database;

  List<Map<String, Object?>> list() => [
    for (final row in database.query(
      'SELECT id, name FROM BookmarkCategory ORDER BY id',
    ))
      {'id': '${row['id']}', 'name': '${row['name'] ?? ''}'},
  ];

  String add(String name) {
    final normalized = name.trim();
    if (normalized.isEmpty) throw ArgumentError.value(name, 'name');
    database.execute('INSERT INTO BookmarkCategory(name) VALUES (?)', [
      normalized,
    ]);
    return '${database.lastInsertRowId}';
  }

  bool remove(String categoryId) {
    final id = int.tryParse(categoryId.trim());
    if (id == null || id <= 0) return false;
    if (database.query('SELECT id FROM BookmarkCategory WHERE id = ? LIMIT 1', [
      id,
    ]).isEmpty) {
      return false;
    }
    database.transaction(() {
      database.execute(
        'UPDATE Bookmark SET categoryId = NULL WHERE categoryId = ?',
        [id],
      );
      database.execute('DELETE FROM BookmarkOrder WHERE category_id = ?', [id]);
      database.execute('DELETE FROM BookmarkCategory WHERE id = ?', [id]);
    });
    return true;
  }
}
