class DesktopApiCategorySearchRow {
  const DesktopApiCategorySearchRow({
    required this.databaseId,
    required this.accountId,
    required this.mode,
    required this.providerId,
    required this.title,
    required this.alias,
    this.activeSub = false,
  });

  final String databaseId;
  final String accountId;
  final String mode;
  final String providerId;
  final String title;
  final String alias;
  final bool activeSub;
}

class DesktopApiCategorySearch {
  const DesktopApiCategorySearch();

  List<Map<String, Object?>> search({
    required List<DesktopApiCategorySearchRow> rows,
    required String accountId,
    required String mode,
    required String term,
  }) {
    final query = term.trim().toLowerCase();
    return [
      for (final row in rows)
        if (row.accountId == accountId &&
            row.mode == mode &&
            (row.title.toLowerCase().contains(query) ||
                row.providerId.toLowerCase().contains(query)))
          {
            'dbId': row.databaseId,
            'title': row.title,
            'alias': row.alias,
            'activeSub': row.activeSub,
          },
    ];
  }
}
