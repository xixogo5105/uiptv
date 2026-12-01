import 'dart:convert';

import 'provider_metadata.dart';

typedef StalkerCatalogueChannel = ({
  String channelId,
  String categoryId,
  String command,
  String name,
  String number,
  String logo,
  String extraJson,
});

/// Reads the provider's nested Stalker catalogue envelope and keeps first rows.
class StalkerCatalogueReader {
  const StalkerCatalogueReader();

  List<StalkerCatalogueChannel> read(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      rethrow;
    }
    if (decoded is! Map) {
      throw const FormatException('Expected a Stalker catalogue object.');
    }

    final rows = <Map<String, Object?>>[];
    void visitEnvelope(Object? value) {
      if (value is! Map) return;
      for (final entry in value.entries) {
        if (entry.key == 'js' && entry.value is Map) {
          visitEnvelope(entry.value);
        } else if ((entry.key == 'js' || entry.key == 'data') &&
            entry.value is List) {
          for (final row in entry.value as List) {
            if (row is! Map) {
              throw const FormatException('Expected a Stalker channel row.');
            }
            rows.add(Map<String, Object?>.from(row));
          }
        }
      }
    }

    visitEnvelope(decoded);
    final unique = <String, StalkerCatalogueChannel>{};
    const compactor = ChannelExtraJsonCompactor();
    for (final row in rows) {
      final channelId = _text(row['id']).trim();
      if (channelId.isEmpty) {
        throw const FormatException('Stalker channel has no provider ID.');
      }
      final name = _text(row['name']);
      final command = _text(row['cmd']);
      final deduplicationKey =
          '$channelId|$command|${name.trim().toLowerCase()}';
      unique.putIfAbsent(
        deduplicationKey,
        () => (
          channelId: channelId,
          categoryId: _text(row['tv_genre_id']),
          command: command,
          name: _text(row['name']),
          number: _text(row['number']),
          logo: _text(row['logo']).isNotEmpty
              ? _text(row['logo'])
              : _text(row['screenshot_uri']),
          extraJson: compactor.compactObject(row),
        ),
      );
    }
    return unique.values.toList(growable: false);
  }

  static String _text(Object? value) => value == null ? '' : value.toString();
}
