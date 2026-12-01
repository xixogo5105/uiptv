import 'dart:convert';

import 'package:desktop_flutter/backend/provider_metadata.dart';
import 'package:test/test.dart';

void main() {
  test('rebuildSameCatalogueWithCompactImportMetadata', () {
    const rebuilder = ProviderMetadataCatalogueCompactor();
    final rows = <MetadataCatalogueRow>[
      _row(
        'Channel',
        id: 'live-1',
        categoryId: 'cat-stalker-row',
        cmd: 'live-command',
        extraJson: _largeMetadata('stalker'),
      ),
      _row(
        'Channel',
        id: 'live-2',
        categoryId: 'cat-m3u-row',
        cmd: 'm3u-command',
        extraJson: _largeMetadata('m3u'),
      ),
      _row(
        'VodChannel',
        id: 'movie-1',
        accountId: 'xtream-account',
        cmd: 'vod-command',
        extraJson: _largeMetadata('xtream-vod'),
      ),
      _row(
        'SeriesChannel',
        id: 'series-1',
        accountId: 'stalker-account',
        cmd: 'series-command',
        extraJson: _largeMetadata('stalker-series'),
      ),
      _row(
        'Bookmark',
        id: 'bookmark-1',
        accountId: 'stalker-account',
        cmd: 'bookmark-command',
        extraJson: _largeMetadata('bookmark'),
      ),
    ];
    final originalJson = jsonEncode(rows.map(_asJson).toList());

    final compact = rebuilder.compactRows(
      accountTypes: const {
        'stalker-account': 'STALKER_PORTAL',
        'xtream-account': 'XTREME_API',
        'm3u-account': 'M3U_LOCAL',
      },
      categoryAccounts: const {
        'cat-stalker-row': 'stalker-account',
        'cat-m3u-row': 'm3u-account',
      },
      rows: rows,
    );

    expect(compact, hasLength(rows.length));
    expect(
      jsonEncode(rows.map(_asJson).toList()),
      originalJson,
      reason: 'The disposable source rows must stay unchanged',
    );
    for (var index = 0; index < rows.length; index++) {
      final before = rows[index];
      final after = compact[index];
      expect(after.table, before.table);
      expect(after.columns.keys, before.columns.keys);
      for (final key in before.columns.keys) {
        if (key == 'extraJson' &&
            _isProviderChannel(
              before,
              {
                'stalker-account': 'STALKER_PORTAL',
                'xtream-account': 'XTREME_API',
                'm3u-account': 'M3U_LOCAL',
              },
              {
                'cat-stalker-row': 'stalker-account',
                'cat-m3u-row': 'm3u-account',
              },
            )) {
          continue;
        }
        expect(
          after.columns[key],
          before.columns[key],
          reason: '${before.table}.$key',
        );
      }
      if (before.table == 'Channel' && before.columns['id'] == 'live-2') {
        expect(
          after.columns['extraJson'],
          before.columns['extraJson'],
          reason: 'M3U metadata remains opaque',
        );
      }
    }
    final compactProviderExtras = compact
        .where(
          (row) => _isProviderChannel(
            row,
            {
              'stalker-account': 'STALKER_PORTAL',
              'xtream-account': 'XTREME_API',
              'm3u-account': 'M3U_LOCAL',
            },
            {
              'cat-stalker-row': 'stalker-account',
              'cat-m3u-row': 'm3u-account',
            },
          ),
        )
        .map((row) => row.columns['extraJson'] as String)
        .toList();
    expect(compactProviderExtras.every((value) => value.length < 2000), isTrue);
  });
}

MetadataCatalogueRow _row(
  String table, {
  required String id,
  String? accountId,
  String? categoryId,
  required String cmd,
  required String extraJson,
}) => MetadataCatalogueRow(
  table: table,
  columns: {
    'id': id,
    'accountId': ?accountId,
    'categoryId': ?categoryId,
    'cmd': cmd,
    'extraJson': extraJson,
    'name': 'Name $id',
  },
);

String _largeMetadata(String label) => jsonEncode({
  'name': label,
  'cmd': 'dedicated-command-must-not-change',
  'cmds': List.filled(300, '$label-provider-command'),
  'provider_internal': {'payload': 'x' * 12000},
});

Map<String, Object?> _asJson(MetadataCatalogueRow row) => {
  'table': row.table,
  'columns': row.columns,
};

bool _isProviderChannel(
  MetadataCatalogueRow row,
  Map<String, String> accountTypes,
  Map<String, String> categoryAccounts,
) {
  if (!const {'Channel', 'VodChannel', 'SeriesChannel'}.contains(row.table)) {
    return false;
  }
  final accountId = row.table == 'Channel'
      ? categoryAccounts[row.columns['categoryId']]
      : row.columns['accountId'] as String?;
  return const {
    'STALKER_PORTAL',
    'XTREME_API',
  }.contains(accountTypes[accountId]);
}
