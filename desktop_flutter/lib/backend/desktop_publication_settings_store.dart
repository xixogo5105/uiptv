import 'dart:collection';

import 'm3u8_publication_service.dart';

class DesktopPublicationSettingsStore {
  static const _validModes = <String>{
    'original',
    'source-dash-category',
    'category-with-source',
    'multi-group',
  };

  String _mode = 'source-dash-category';
  final LinkedHashSet<String> _accountIds = LinkedHashSet<String>();
  final LinkedHashMap<(String, String), bool> _categories =
      LinkedHashMap<(String, String), bool>();
  final LinkedHashMap<(String, String, String), bool> _channels =
      LinkedHashMap<(String, String, String), bool>();

  int save(Map<String, Object?> body) {
    final mode = body['mode'];
    final accountIds = body['accountIds'];
    final categories = body['categories'];
    final channels = body['channels'];
    if (mode is! String || !_validModes.contains(mode) ||
        accountIds is! List || categories is! List || channels is! List) {
      return 400;
    }
    if (accountIds.any((id) => id is! String) ||
        categories.any((row) => !_validCategory(row)) ||
        channels.any((row) => !_validChannel(row))) {
      return 400;
    }

    _mode = mode;
    _accountIds
      ..clear()
      ..addAll((accountIds as List).cast<String>());
    _categories
      ..clear()
      ..addEntries((categories as List).cast<Map>().map((row) => MapEntry(
            (row['accountId'] as String, row['category'] as String),
            row['selected'] as bool,
          )));
    _channels
      ..clear()
      ..addEntries((channels as List).cast<Map>().map((row) => MapEntry(
            (
              row['accountId'] as String,
              row['category'] as String,
              row['channelId'] as String,
            ),
            row['selected'] as bool,
          )));
    return 200;
  }

  Map<String, Object?> read() => {
    'mode': _mode,
    'accountIds': List<String>.unmodifiable(_accountIds),
    'categories': [
      for (final entry in _categories.entries)
        {
          'accountId': entry.key.$1,
          'category': entry.key.$2,
          'selected': entry.value,
        },
    ],
    'channels': [
      for (final entry in _channels.entries)
        {
          'accountId': entry.key.$1,
          'category': entry.key.$2,
          'channelId': entry.key.$3,
          'selected': entry.value,
        },
    ],
  };

  M3u8PublicationSelectionState selectionState() =>
      M3u8PublicationSelectionState(
        accountIds: _accountIds,
        categorySelections: _categories,
        channelSelections: _channels,
      );

  PublishedCategoryMode get categoryMode =>
      PublishedCategoryMode.fromPersistedValue(_mode);

  bool _validCategory(Object? value) =>
      value is Map &&
      value['accountId'] is String &&
      value['category'] is String &&
      value['selected'] is bool;

  bool _validChannel(Object? value) =>
      value is Map &&
      value['accountId'] is String &&
      value['category'] is String &&
      value['channelId'] is String &&
      value['selected'] is bool;
}
