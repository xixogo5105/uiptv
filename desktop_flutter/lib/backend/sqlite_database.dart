import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _OpenNative = Int32 Function(
  Pointer<Utf8>,
  Pointer<Pointer<Void>>,
  Int32,
  Pointer<Utf8>,
);
typedef _OpenDart = int Function(
  Pointer<Utf8>,
  Pointer<Pointer<Void>>,
  int,
  Pointer<Utf8>,
);
typedef _CloseNative = Int32 Function(Pointer<Void>);
typedef _CloseDart = int Function(Pointer<Void>);
typedef _ExecNative = Int32 Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Pointer<
    NativeFunction<
      Pointer<Void> Function(
        Pointer<Void>,
        Int32,
        Pointer<Pointer<Utf8>>,
        Pointer<Pointer<Utf8>>,
      )
    >
  >,
  Pointer<Void>,
  Pointer<Pointer<Utf8>>,
);
typedef _ExecDart = int Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Pointer<
    NativeFunction<
      Pointer<Void> Function(
        Pointer<Void>,
        Int32,
        Pointer<Pointer<Utf8>>,
        Pointer<Pointer<Utf8>>,
      )
    >
  >,
  Pointer<Void>,
  Pointer<Pointer<Utf8>>,
);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);
typedef _PrepareNative = Int32 Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Int32,
  Pointer<Pointer<Void>>,
  Pointer<Pointer<Utf8>>,
);
typedef _PrepareDart = int Function(
  Pointer<Void>,
  Pointer<Utf8>,
  int,
  Pointer<Pointer<Void>>,
  Pointer<Pointer<Utf8>>,
);
typedef _StepNative = Int32 Function(Pointer<Void>);
typedef _StepDart = int Function(Pointer<Void>);
typedef _FinalizeNative = Int32 Function(Pointer<Void>);
typedef _FinalizeDart = int Function(Pointer<Void>);
typedef _ColumnCountNative = Int32 Function(Pointer<Void>);
typedef _ColumnCountDart = int Function(Pointer<Void>);
typedef _ColumnNameNative = Pointer<Utf8> Function(Pointer<Void>, Int32);
typedef _ColumnNameDart = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _ColumnTypeNative = Int32 Function(Pointer<Void>, Int32);
typedef _ColumnTypeDart = int Function(Pointer<Void>, int);
typedef _ColumnInt64Native = Int64 Function(Pointer<Void>, Int32);
typedef _ColumnInt64Dart = int Function(Pointer<Void>, int);
typedef _ColumnDoubleNative = Double Function(Pointer<Void>, Int32);
typedef _ColumnDoubleDart = double Function(Pointer<Void>, int);
typedef _ColumnTextNative = Pointer<Utf8> Function(Pointer<Void>, Int32);
typedef _ColumnTextDart = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _ColumnBlobNative = Pointer<Void> Function(Pointer<Void>, Int32);
typedef _ColumnBlobDart = Pointer<Void> Function(Pointer<Void>, int);
typedef _ColumnBytesNative = Int32 Function(Pointer<Void>, Int32);
typedef _ColumnBytesDart = int Function(Pointer<Void>, int);
typedef _BindNullNative = Int32 Function(Pointer<Void>, Int32);
typedef _BindNullDart = int Function(Pointer<Void>, int);
typedef _BindInt64Native = Int32 Function(Pointer<Void>, Int32, Int64);
typedef _BindInt64Dart = int Function(Pointer<Void>, int, int);
typedef _BindDoubleNative = Int32 Function(Pointer<Void>, Int32, Double);
typedef _BindDoubleDart = int Function(Pointer<Void>, int, double);
typedef _BindTextNative = Int32 Function(
  Pointer<Void>,
  Int32,
  Pointer<Utf8>,
  Int32,
  Pointer<Void>,
);
typedef _BindTextDart = int Function(
  Pointer<Void>,
  int,
  Pointer<Utf8>,
  int,
  Pointer<Void>,
);
typedef _BindBlobNative = Int32 Function(
  Pointer<Void>,
  Int32,
  Pointer<Uint8>,
  Int32,
  Pointer<Void>,
);
typedef _BindBlobDart = int Function(
  Pointer<Void>,
  int,
  Pointer<Uint8>,
  int,
  Pointer<Void>,
);
typedef _ChangesNative = Int32 Function(Pointer<Void>);
typedef _ChangesDart = int Function(Pointer<Void>);
typedef _LastInsertIdNative = Int64 Function(Pointer<Void>);
typedef _LastInsertIdDart = int Function(Pointer<Void>);
typedef _BusyTimeoutNative = Int32 Function(Pointer<Void>, Int32);
typedef _BusyTimeoutDart = int Function(Pointer<Void>, int);
typedef _ErrorMessageNative = Pointer<Utf8> Function(Pointer<Void>);
typedef _ErrorMessageDart = Pointer<Utf8> Function(Pointer<Void>);
typedef _BackupInitNative = Pointer<Void> Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Pointer<Void>,
  Pointer<Utf8>,
);
typedef _BackupInitDart = Pointer<Void> Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Pointer<Void>,
  Pointer<Utf8>,
);
typedef _BackupStepNative = Int32 Function(Pointer<Void>, Int32);
typedef _BackupStepDart = int Function(Pointer<Void>, int);
typedef _BackupFinishNative = Int32 Function(Pointer<Void>);
typedef _BackupFinishDart = int Function(Pointer<Void>);
typedef _GetAutocommitNative = Int32 Function(Pointer<Void>);
typedef _GetAutocommitDart = int Function(Pointer<Void>);

class SqliteDatabaseException implements Exception {
  const SqliteDatabaseException(this.message, this.code);

  final String message;
  final int code;

  @override
  String toString() => 'SqliteDatabaseException($code): $message';
}

/// Small SQLite FFI adapter shared by persistence, migrations, and snapshots.
///
/// The desktop bundle must make a SQLite shared library available. macOS and
/// Linux use their system library; Windows resolves `sqlite3.dll` from the
/// executable search path.
class SqliteDatabase {
  SqliteDatabase._(this._database);

  static const int _openReadWrite = 0x00000002;
  static const int _openCreate = 0x00000004;
  static const int _openFullMutex = 0x00010000;
  static const int _ok = 0;
  static const int _row = 100;
  static const int _done = 101;
  static const int _null = 5;
  static const int _integer = 1;
  static const int _float = 2;
  static const int _text = 3;
  static const int _blob = 4;

  static final _bindings = _SqliteBindings(_loadSqliteLibrary());

  Pointer<Void> _database;
  bool _closed = false;

  static SqliteDatabase open(
    String path, {
    Duration busyTimeout = const Duration(seconds: 5),
  }) {
    final filename = path.toNativeUtf8();
    final databaseOut = calloc<Pointer<Void>>();
    try {
      final result = _bindings.open(
        filename,
        databaseOut,
        _openReadWrite | _openCreate | _openFullMutex,
        nullptr,
      );
      final database = databaseOut.value;
      if (result != _ok) {
        final message = database == nullptr
            ? 'Unable to open SQLite database at $path'
            : _bindings.errorMessage(database);
        if (database != nullptr) _bindings.close(database);
        throw SqliteDatabaseException(message, result);
      }
      final connection = SqliteDatabase._(database);
      connection._bindingsChecked(
        _bindings.busyTimeout(database, busyTimeout.inMilliseconds),
      );
      return connection;
    } finally {
      calloc.free(filename);
      calloc.free(databaseOut);
    }
  }

  /// Reopens this connection object after an atomic database-file restore.
  /// Existing stores can keep their reference to this object.
  void reopen(String path) {
    if (!_closed) close();
    final replacement = SqliteDatabase.open(path);
    _database = replacement._database;
    replacement._closed = true;
    _closed = false;
  }

  int get changes => _bindings.changes(_requireOpen());

  int get lastInsertRowId => _bindings.lastInsertId(_requireOpen());

  void executeScript(String sql) {
    _ensureOpen();
    final nativeSql = sql.toNativeUtf8();
    final errorOut = calloc<Pointer<Utf8>>();
    try {
      final result = _bindings.executeScript(
        _database,
        nativeSql,
        nullptr,
        nullptr,
        errorOut,
      );
      if (result != _ok) {
        final message = errorOut.value == nullptr
            ? _bindings.errorMessage(_database)
            : errorOut.value.toDartString();
        if (errorOut.value != nullptr) _bindings.free(errorOut.value.cast());
        throw SqliteDatabaseException(message, result);
      }
    } finally {
      calloc.free(errorOut);
      calloc.free(nativeSql);
    }
  }

  int execute(String sql, [List<Object?> parameters = const []]) {
    final statement = _prepare(sql, parameters);
    try {
      final result = _bindings.step(statement);
      if (result != _done) _throwSqlite(result);
      return changes;
    } finally {
      _bindings.finalize(statement);
    }
  }

  List<Map<String, Object?>> query(
    String sql, [
    List<Object?> parameters = const [],
  ]) {
    final statement = _prepare(sql, parameters);
    try {
      final columns = _bindings.columnCount(statement);
      final names = [
        for (var index = 0; index < columns; index++)
          _bindings.columnName(statement, index).toDartString(),
      ];
      final rows = <Map<String, Object?>>[];
      while (true) {
        final result = _bindings.step(statement);
        if (result == _done) break;
        if (result != _row) _throwSqlite(result);
        rows.add({
          for (var index = 0; index < columns; index++)
            names[index]: _columnValue(statement, index),
        });
      }
      return rows;
    } finally {
      _bindings.finalize(statement);
    }
  }

  T transaction<T>(T Function() body) {
    executeScript('BEGIN IMMEDIATE');
    try {
      final result = body();
      executeScript('COMMIT');
      return result;
    } catch (_) {
      try {
        executeScript('ROLLBACK');
      } on Object {
        // Preserve the original error if rollback also fails.
      }
      rethrow;
    }
  }

  int get freelistCount =>
      (query('PRAGMA freelist_count').single.values.first as num).toInt();

  String integrityCheck() =>
      query('PRAGMA integrity_check').single.values.first?.toString() ?? '';

  int get userVersion =>
      (query('PRAGMA user_version').single.values.first as num).toInt();

  int get pageSize =>
      (query('PRAGMA page_size').single.values.first as num).toInt();

  String get journalMode =>
      query('PRAGMA journal_mode').single.values.first
          ?.toString()
          .toLowerCase() ??
      '';

  bool get inTransaction => _bindings.getAutocommit(_requireOpen()) == 0;

  /// Copies a consistent database snapshot using SQLite's backup API.
  void backupTo(SqliteDatabase target, {int pagesPerStep = 64}) {
    _ensureOpen();
    target._ensureOpen();
    final main = 'main'.toNativeUtf8();
    final backup = _bindings.backupInit(
      target._database,
      main,
      _database,
      main,
    );
    calloc.free(main);
    if (backup == nullptr) {
      target._throwSqlite(_bindings.errorCode(target._database));
    }
    var busyRetries = 0;
    try {
      while (true) {
        final result = _bindings.backupStep(backup, pagesPerStep);
        if (result == _done) break;
        if (result == 5 || result == 6) {
          if (++busyRetries > 20) target._throwSqlite(result);
          sleep(const Duration(milliseconds: 10));
          continue;
        }
        busyRetries = 0;
        if (result != _ok) target._throwSqlite(result);
      }
    } finally {
      final result = _bindings.backupFinish(backup);
      if (result != _ok) target._throwSqlite(result);
    }
  }

  void close() {
    if (_closed) return;
    final result = _bindings.close(_database);
    if (result != _ok) _throwSqlite(result);
    _closed = true;
  }

  Pointer<Void> _prepare(String sql, List<Object?> parameters) {
    _ensureOpen();
    final nativeSql = sql.toNativeUtf8();
    final statementOut = calloc<Pointer<Void>>();
    try {
      final result = _bindings.prepare(
        _database,
        nativeSql,
        -1,
        statementOut,
        nullptr,
      );
      _bindingsChecked(result);
      final statement = statementOut.value;
      for (var index = 0; index < parameters.length; index++) {
        _bind(statement, index + 1, parameters[index]);
      }
      return statement;
    } catch (_) {
      if (statementOut.value != nullptr) {
        _bindings.finalize(statementOut.value);
      }
      rethrow;
    } finally {
      calloc.free(nativeSql);
      calloc.free(statementOut);
    }
  }

  void _bind(Pointer<Void> statement, int index, Object? value) {
    final result = switch (value) {
      null => _bindings.bindNull(statement, index),
      bool value => _bindings.bindInt64(statement, index, value ? 1 : 0),
      int value => _bindings.bindInt64(statement, index, value),
      double value => _bindings.bindDouble(statement, index, value),
      String value => _bindString(statement, index, value),
      List<int> value => _bindBytes(statement, index, value),
      _ => throw ArgumentError.value(
        value,
        'value',
        'Unsupported SQLite value',
      ),
    };
    _bindingsChecked(result);
  }

  int _bindString(Pointer<Void> statement, int index, String value) {
    final text = value.toNativeUtf8();
    try {
      return _bindings.bindText(
        statement,
        index,
        text,
        utf8.encode(value).length,
        Pointer.fromAddress(-1),
      );
    } finally {
      calloc.free(text);
    }
  }

  int _bindBytes(Pointer<Void> statement, int index, List<int> value) {
    final bytes = Uint8List.fromList(value);
    final nativeBytes = calloc<Uint8>(bytes.length);
    try {
      nativeBytes.asTypedList(bytes.length).setAll(0, bytes);
      return _bindings.bindBlob(
        statement,
        index,
        nativeBytes,
        bytes.length,
        Pointer.fromAddress(-1),
      );
    } finally {
      calloc.free(nativeBytes);
    }
  }

  Object? _columnValue(Pointer<Void> statement, int index) =>
      switch (_bindings.columnType(statement, index)) {
        _null => null,
        _integer => _bindings.columnInt64(statement, index),
        _float => _bindings.columnDouble(statement, index),
        _text => _bindings.columnText(statement, index).toDartString(),
        _blob =>
          _bindings
              .columnBlob(statement, index)
              .cast<Uint8>()
              .asTypedList(_bindings.columnBytes(statement, index))
              .toList(growable: false),
        _ => null,
      };

  void _bindingsChecked(int result) {
    if (result != _ok) _throwSqlite(result);
  }

  void _throwSqlite(int result) =>
      throw SqliteDatabaseException(_bindings.errorMessage(_database), result);

  Pointer<Void> _requireOpen() {
    _ensureOpen();
    return _database;
  }

  void _ensureOpen() {
    if (_closed) throw StateError('SQLite connection is closed');
  }
}

class _SqliteBindings {
  _SqliteBindings(DynamicLibrary library)
    : open = library.lookupFunction<_OpenNative, _OpenDart>('sqlite3_open_v2'),
      close = library.lookupFunction<_CloseNative, _CloseDart>(
        'sqlite3_close_v2',
      ),
      executeScript = library.lookupFunction<_ExecNative, _ExecDart>(
        'sqlite3_exec',
      ),
      free = library.lookupFunction<_FreeNative, _FreeDart>('sqlite3_free'),
      prepare = library.lookupFunction<_PrepareNative, _PrepareDart>(
        'sqlite3_prepare_v2',
      ),
      step = library.lookupFunction<_StepNative, _StepDart>('sqlite3_step'),
      finalize = library.lookupFunction<_FinalizeNative, _FinalizeDart>(
        'sqlite3_finalize',
      ),
      columnCount = library
          .lookupFunction<_ColumnCountNative, _ColumnCountDart>(
            'sqlite3_column_count',
          ),
      columnName = library.lookupFunction<_ColumnNameNative, _ColumnNameDart>(
        'sqlite3_column_name',
      ),
      columnType = library.lookupFunction<_ColumnTypeNative, _ColumnTypeDart>(
        'sqlite3_column_type',
      ),
      columnInt64 = library
          .lookupFunction<_ColumnInt64Native, _ColumnInt64Dart>(
            'sqlite3_column_int64',
          ),
      columnDouble = library
          .lookupFunction<_ColumnDoubleNative, _ColumnDoubleDart>(
            'sqlite3_column_double',
          ),
      columnText = library.lookupFunction<_ColumnTextNative, _ColumnTextDart>(
        'sqlite3_column_text',
      ),
      columnBlob = library.lookupFunction<_ColumnBlobNative, _ColumnBlobDart>(
        'sqlite3_column_blob',
      ),
      columnBytes = library
          .lookupFunction<_ColumnBytesNative, _ColumnBytesDart>(
            'sqlite3_column_bytes',
          ),
      bindNull = library.lookupFunction<_BindNullNative, _BindNullDart>(
        'sqlite3_bind_null',
      ),
      bindInt64 = library.lookupFunction<_BindInt64Native, _BindInt64Dart>(
        'sqlite3_bind_int64',
      ),
      bindDouble = library.lookupFunction<_BindDoubleNative, _BindDoubleDart>(
        'sqlite3_bind_double',
      ),
      bindText = library.lookupFunction<_BindTextNative, _BindTextDart>(
        'sqlite3_bind_text',
      ),
      bindBlob = library.lookupFunction<_BindBlobNative, _BindBlobDart>(
        'sqlite3_bind_blob',
      ),
      changes = library.lookupFunction<_ChangesNative, _ChangesDart>(
        'sqlite3_changes',
      ),
      lastInsertId = library
          .lookupFunction<_LastInsertIdNative, _LastInsertIdDart>(
            'sqlite3_last_insert_rowid',
          ),
      busyTimeout = library
          .lookupFunction<_BusyTimeoutNative, _BusyTimeoutDart>(
            'sqlite3_busy_timeout',
          ),
      backupInit = library.lookupFunction<_BackupInitNative, _BackupInitDart>(
        'sqlite3_backup_init',
      ),
      backupStep = library.lookupFunction<_BackupStepNative, _BackupStepDart>(
        'sqlite3_backup_step',
      ),
      backupFinish = library
          .lookupFunction<_BackupFinishNative, _BackupFinishDart>(
            'sqlite3_backup_finish',
          ),
      getAutocommit = library
          .lookupFunction<_GetAutocommitNative, _GetAutocommitDart>(
            'sqlite3_get_autocommit',
          ),
      _errorMessage = library
          .lookupFunction<_ErrorMessageNative, _ErrorMessageDart>(
            'sqlite3_errmsg',
          ),
      _errorCode = library.lookupFunction<_ColumnCountNative, _ColumnCountDart>(
        'sqlite3_errcode',
      );

  final _OpenDart open;
  final _CloseDart close;
  final _ExecDart executeScript;
  final _FreeDart free;
  final _PrepareDart prepare;
  final _StepDart step;
  final _FinalizeDart finalize;
  final _ColumnCountDart columnCount;
  final _ColumnNameDart columnName;
  final _ColumnTypeDart columnType;
  final _ColumnInt64Dart columnInt64;
  final _ColumnDoubleDart columnDouble;
  final _ColumnTextDart columnText;
  final _ColumnBlobDart columnBlob;
  final _ColumnBytesDart columnBytes;
  final _BindNullDart bindNull;
  final _BindInt64Dart bindInt64;
  final _BindDoubleDart bindDouble;
  final _BindTextDart bindText;
  final _BindBlobDart bindBlob;
  final _ChangesDart changes;
  final _LastInsertIdDart lastInsertId;
  final _BusyTimeoutDart busyTimeout;
  final _BackupInitDart backupInit;
  final _BackupStepDart backupStep;
  final _BackupFinishDart backupFinish;
  final _GetAutocommitDart getAutocommit;
  final _ErrorMessageDart _errorMessage;
  final int Function(Pointer<Void>) _errorCode;

  String errorMessage(Pointer<Void> database) =>
      _errorMessage(database).toDartString();

  int errorCode(Pointer<Void> database) => _errorCode(database);
}

DynamicLibrary _loadSqliteLibrary() {
  final candidates = Platform.isMacOS
      ? const ['/usr/lib/libsqlite3.dylib', 'libsqlite3.dylib']
      : Platform.isLinux
      ? const ['libsqlite3.so.0', 'libsqlite3.so']
      : Platform.isWindows
      ? const ['sqlite3.dll']
      : const <String>[];
  for (final candidate in candidates) {
    try {
      return DynamicLibrary.open(candidate);
    } on ArgumentError {
      // Try the next platform library name.
    }
  }
  throw UnsupportedError(
    'SQLite shared library is unavailable for ${Platform.operatingSystem}',
  );
}
