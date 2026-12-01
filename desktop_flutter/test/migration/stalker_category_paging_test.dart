import 'package:desktop_flutter/backend/stalker_category_paging.dart';
import 'package:test/test.dart';

void main() {
  test('categoryOnlyPortalLoadsEveryPageBeyondFormer24RequestLimit', () async {
    var pages = 0;
    final result = await const StalkerCategoryPageLoader().reload(
      fetchGenres: () async => const [
        {'id': '10', 'title': 'News', 'alias': 'news'},
      ],
      fetchPage: ({required categoryId, required page}) async {
        pages++;
        return {
          'total_items': 30,
          'max_page_items': 1,
          'data': [
            {
              'id': page,
              'name': 'Channel $page',
              'number': '$page',
              'cmd': 'http://example.invalid/stream',
              'cmd_1': '',
              'cmd_2': '',
              'cmd_3': '',
              'logo': '',
              'tv_genre_id': categoryId,
            },
          ],
        };
      },
      existing: const StalkerCacheSnapshot(
        categoryTitles: ['Existing'],
        channels: [
          StalkerChannel(
            id: 'old',
            name: 'Existing channel',
            categoryId: 'old',
          ),
        ],
      ),
    );

    expect(result.channels, hasLength(30));
    expect(result.channels.first.id, '1');
    expect(result.channels.last.id, '30');
    expect(result.categoryTitles, ['News']);
    expect(pages, 30);
    expect(result.channels.first.command, 'http://example.invalid/stream');
    expect(result.channels.first.number, '0');
  });

  test('failedLaterPagePreservesExistingCache', () async {
    var pages = 0;
    const existing = StalkerCacheSnapshot(
      categoryTitles: ['Existing'],
      channels: [
        StalkerChannel(id: 'old', name: 'Existing channel', categoryId: 'old'),
      ],
    );
    await expectLater(
      const StalkerCategoryPageLoader().reload(
        fetchGenres: () async => const [
          {'id': '10', 'title': 'News', 'alias': 'news'},
        ],
        fetchPage: ({required categoryId, required page}) async {
          pages++;
          if (page == 25) throw StateError('provider returned 503');
          return {
            'total_items': 30,
            'max_page_items': 1,
            'data': [
              {'id': page, 'name': 'Channel $page', 'tv_genre_id': categoryId},
            ],
          };
        },
        existing: existing,
      ),
      throwsStateError,
    );
    expect(pages, 26);
    expect(existing.categoryTitles, ['Existing']);
    expect(existing.channels, hasLength(1));
    expect(existing.channels.single.name, 'Existing channel');
  });
}
