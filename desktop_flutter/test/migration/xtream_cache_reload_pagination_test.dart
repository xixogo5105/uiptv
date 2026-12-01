import 'package:desktop_flutter/backend/xtreme_cache_reload_contract.dart';
import 'package:test/test.dart';

void main() {
  test('XtremeCacheReloadNetworkTest categoryOnlyProviderLoadsAll62CategoriesBeyondFormerRequestLimit', () async {
    var calls = 0;

    Future<List<Map<String, Object?>>> request({
      required String action,
      String? categoryId,
    }) async {
      calls++;
      if (action == 'get_live_categories') {
        return List.generate(
          62,
          (index) => {
            'category_id': index + 1,
            'category_name': 'Category ${index + 1}',
          },
        );
      }
      if (action == 'get_live_streams') {
        expect(
          categoryId,
          isNotNull,
          reason:
              'A category-only provider rejects all-channel stream requests',
        );
        return [
          {
            'stream_id': categoryId,
            'name': 'Channel $categoryId',
            'epg_channel_id': 'guide-$categoryId',
            'cmds': ['unused'],
          },
        ];
      }
      return const [];
    }

    final result = await const XtreamCacheReloadService().reload(
      request: request,
    );

    expect(result.channels, hasLength(62));
    expect(result.channels.first.extraMetadata, isNot(contains('cmds')));
    expect(
      result.channels.first.extraMetadata['epg_channel_id'],
      startsWith('guide-'),
    );
    expect(calls, 66);
  });
}
