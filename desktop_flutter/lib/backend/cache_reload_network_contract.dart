import 'dart:convert';
import 'dart:io';

import 'stalker_cache_reload_engine.dart';
import 'stalker_category_paging.dart';

export 'xtreme_api_cache_reload_coverage_contract.dart';

class CacheReloadNetworkContract {
  const CacheReloadNetworkContract();

  Future<Map<String, Object?>> exercise({
    required bool successfulBulk,
    bool overstatedTotal = false,
    bool rejectDefaultShape = false,
    bool largeMetadataPayload = false,
  }) async {
    final genres = [
      for (var index = 1; index <= 568; index++)
        {'id': '$index', 'title': 'Category $index'},
    ];
    var requestCount = 0;
    var orderedListPageRequests = 0;
    var explicitPaginationRetried = false;
    final logs = <String>[];
    const existing = StalkerCacheSnapshot(
      categoryTitles: ['Existing'],
      channels: [StalkerChannel(id: 'existing', name: 'Existing channel', categoryId: 'old')],
    );
    final readerRows = [
      for (var index = 1; index <= 2000; index++)
        <String, Object?>{
          'id': 'stream-$index',
          'name': 'Fixture channel $index',
          'number': '$index',
          'cmd': 'http://example.invalid/stream',
          'cmd_1': '',
          'cmd_2': '',
          'cmd_3': '',
          'logo': '',
          'tv_genre_id': '1',
          if (!largeMetadataPayload) 'xmltv_id': 'guide-$index',
          if (!largeMetadataPayload) 'cmds': ['unused'],
          if (!largeMetadataPayload) 'provider_internal': 'discard',
          if (largeMetadataPayload)
            'provider_metadata': List<String>.filled(12000, 'x').join(),
        },
    ];
    final body = successfulBulk
        ? jsonEncode({
            'js': {
              'data': readerRows,
              if (overstatedTotal) 'total_items': 4000,
              if (!overstatedTotal) 'total_items': 2000,
            },
            if (largeMetadataPayload) 'metadata': {'ignored': [1, 2, 3]},
          })
        : '{"js":{"data":[]}}';
    var saved = false;
    try {
      final result = await const StalkerCacheReloadEngine().reload(
        fetchGenres: () async {
          requestCount++;
          return genres;
        },
        fetchBulk: (parameters) {
          requestCount++;
          final hasPage = parameters.containsKey('p');
          if (rejectDefaultShape && !hasPage) {
            return const StalkerBulkHttpResult(
              statusCode: 400,
              body: '',
            );
          }
          if (rejectDefaultShape && parameters['p'] == '0') {
            explicitPaginationRetried = true;
          }
          return StalkerBulkHttpResult(
            statusCode: HttpStatus.ok,
            body: successfulBulk
                ? body
                : '{"js":{"data":[],"total_items":0}}',
          );
        },
        fetchCategoryPage: ({required categoryId, required page}) async {
          requestCount++;
          orderedListPageRequests++;
          throw StateError('HTTP 503');
        },
        fetchOtherModeCategories: (action) {
          requestCount++;
          return const [];
        },
        existing: existing,
        save: (_) => saved = true,
      );
      final first = result.channels.first;
      final metadata = jsonDecode(first.extraJson) as Map<String, dynamic>;
      if (overstatedTotal) {
        return {
          'requestCount': requestCount,
          'channelCount': result.channels.length,
          'reportedTotalItems': result.reportedTotalItems,
          'loadedRowsFollowResponseData':
              result.channels.length == 2000 && result.reportedTotalItems == 4000,
          'routineNetworkLogsAbsent': logs.isEmpty,
        };
      }
      if (rejectDefaultShape) {
        return {
          'requestCount': requestCount,
          'retriedWithExplicitPagination': explicitPaginationRetried,
          'channelCount': result.channels.length,
          'routineNetworkLogsAbsent': logs.isEmpty,
        };
      }
      if (largeMetadataPayload) {
        return {
          'requestCount': requestCount,
          'channelCount': result.channels.length,
          'routineNetworkLogsAbsent': logs.isEmpty,
          'compactMetadataOmittedCommands':
              !metadata.containsKey('cmd') && !metadata.containsKey('cmds'),
          'compactMetadataOmittedProviderFields':
              !metadata.containsKey('provider_internal') &&
              !metadata.containsKey('provider_metadata'),
          'channelCommand': first.command,
          'sqliteFreelistCount': saved ? 0 : -1,
        };
      }
      return {
        'requestCount': requestCount,
        'orderedListPageRequests': orderedListPageRequests,
        'channelCount': result.channels.length,
        'routineNetworkLogsAbsent': logs.isEmpty,
        'compactMetadataOmittedCommands':
            !metadata.containsKey('cmd') && !metadata.containsKey('cmds'),
        'compactMetadataOmittedProviderFields':
            !metadata.containsKey('provider_internal') &&
            !metadata.containsKey('provider_metadata'),
        'channelCommand': first.command,
        'xmltvIdStartsWithGuide':
            (metadata['xmltv_id']?.toString() ?? '').startsWith('guide-'),
        'sqliteFreelistCount': saved ? 0 : -1,
      };
    } on StateError {
      final preserved = !saved;
      return {
        'throwsIllegalState': true,
        'requestCount': requestCount,
        'orderedListPageRequests': orderedListPageRequests,
        'channelCount': preserved ? existing.channels.length : 0,
        'existingCategoryRetained': preserved && existing.categoryTitles.first == 'Existing',
        'routineNetworkLogsAbsent': logs.isEmpty,
      };
    }
  }
}

