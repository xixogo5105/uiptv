class DatabaseAccessException implements Exception {
  const DatabaseAccessException(this.message, [this.cause]);

  final String message;
  final Object? cause;
}
