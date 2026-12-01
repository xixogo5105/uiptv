import 'dart:io';

import 'package:desktop_flutter/backend/content_filter_contract.dart';
import 'package:test/test.dart';

void main() {
  group('ContentFilterFlowTest', () {
    late String channelFixture;
    late String categoryFixture;
    const filters = ContentFilterContract();

    setUpAll(() {
      channelFixture = File('test/migration/fixtures/itv_channels_filter_case.json').readAsStringSync();
      categoryFixture = File('test/migration/fixtures/categories_filter_case.json').readAsStringSync();
    });

    test('parseItvChannels_fromJsonFile_censorTrue_keepsCensoredItemsForParentalLockGate', () {
      final channels = filters.parseItvChannels(
        channelFixture,
        settings: const ContentFilterSettings(
          categoryFilter: '', channelFilter: 'premium', pauseFiltering: false,
        ),
        censor: true,
      );
      expect(channels, hasLength(2));
      expect(channels.map((channel) => channel.name), ['Sports Live', 'Kids Plus']);
    });

    test('parseItvChannels_fromJsonFile_censorFalse_returnsAllChannels', () {
      final channels = filters.parseItvChannels(
        channelFixture,
        settings: const ContentFilterSettings(
          categoryFilter: '', channelFilter: 'premium', pauseFiltering: false,
        ),
        censor: false,
      );
      expect(channels, hasLength(3));
    });

    test('parseCategories_fromJsonFile_censorTrue_keepsCensoredItemsForParentalLockGate', () {
      final categories = filters.parseCategories(
        categoryFixture,
        settings: const ContentFilterSettings(
          categoryFilter: 'premium', channelFilter: '', pauseFiltering: false,
        ),
        censor: true,
      );
      expect(categories, hasLength(2));
      expect(categories.map((category) => category.title), ['Sports', 'Documentary']);
    });

    test('parseCategories_fromJsonFile_pauseFilteringTrue_returnsAllCategories', () {
      final categories = filters.parseCategories(
        categoryFixture,
        settings: const ContentFilterSettings(
          categoryFilter: 'premium', channelFilter: '', pauseFiltering: true,
        ),
        censor: true,
      );
      expect(categories, hasLength(3));
    });

    test('parseCategories_trailingCommaInFilter_doesNotRemoveEverything', () {
      final categories = filters.parseCategories(
        categoryFixture,
        settings: const ContentFilterSettings(
          categoryFilter: 'premium,', channelFilter: '', pauseFiltering: false,
        ),
        censor: true,
      );
      expect(categories.map((category) => category.title), ['Sports', 'Documentary']);
    });

    test('parseItvChannels_trailingCommaInFilter_doesNotRemoveEverything', () {
      final channels = filters.parseItvChannels(
        channelFixture,
        settings: const ContentFilterSettings(
          categoryFilter: '', channelFilter: 'premium,', pauseFiltering: false,
        ),
        censor: true,
      );
      expect(channels.map((channel) => channel.name), ['Sports Live', 'Kids Plus']);
    });

    test('streamedXtremeVodAppliesChannelFilterBeforeFirstRender', () {
      const providerRows = [
        FilteredChannel(id: 'fr-1', name: '|FR| Hidden title', censored: false),
        FilteredChannel(id: 'en-1', name: '|EN| Visible title', censored: false),
      ];
      final result = filters.streamXtremeVod(
        categoryFilter: 'fr|', providerChannels: providerRows,
      );

      expect(result.visibleChannels.map((channel) => channel.id), ['en-1']);
      expect(result.renderedBatches.expand((batch) => batch).map((channel) => channel.id), ['en-1']);
      expect(result.cachedChannelCount, 2,
          reason: 'Filtered titles remain cached; the filter controls visibility only');
    });
  });
}
