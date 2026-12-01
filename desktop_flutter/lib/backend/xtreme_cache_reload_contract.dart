import 'dart:convert';

import 'provider_metadata.dart';

class XtreamReloadChannel {
  const XtreamReloadChannel({
    required this.channelId,
    required this.name,
    required this.extraMetadata,
  });

  final String channelId;
  final String name;
  final Map<String, Object?> extraMetadata;
}

class XtreamCacheReloadResult {
  const XtreamCacheReloadResult({required this.channels});

  final List<XtreamReloadChannel> channels;
}

typedef XtreamCategoryPageRequest =
    Future<List<Map<String, Object?>>> Function({
      required String action,
      String? categoryId,
    });

class XtreamCacheReloadService {
  const XtreamCacheReloadService();

  Future<XtreamCacheReloadResult> reload({
    required XtreamCategoryPageRequest request,
  }) async {
    final categories = await request(action: 'get_live_categories');
    final channels = <XtreamReloadChannel>[];

    // Some Xtream servers reject an unfiltered stream list. Probe it once, then
    // use each live category as the bounded fallback, matching the Java cache
    // reloader's request sequence.
    List<Map<String, Object?>> globalChannels = const [];
    try {
      globalChannels = await request(action: 'get_live_streams');
    } catch (_) {
      // A global catalogue failure is expected for category-only providers.
    }
    if (globalChannels.isNotEmpty) {
      channels.addAll(globalChannels.map(_parseChannel));
    } else {
      for (final category in categories) {
        final categoryId = _text(category['category_id']);
        if (categoryId.isEmpty) continue;
        try {
          final rows = await request(
            action: 'get_live_streams',
            categoryId: categoryId,
          );
          channels.addAll(rows.map(_parseChannel));
        } catch (error) {
          throw StateError('Category fetch failed; keeping existing cache: $error');
        }
      }
    }

    // The live cache refresh also stores category lists for VOD and series.
    // Preserve the provider's standard ordering and always restore live mode
    // at the request boundary (there is no mutable account object in Dart).
    await request(action: 'get_vod_categories');
    await request(action: 'get_series_categories');
    return XtreamCacheReloadResult(channels: List.unmodifiable(channels));
  }

  XtreamReloadChannel _parseChannel(Map<String, Object?> row) {
    const compactor = ChannelExtraJsonCompactor();
    final extra = jsonDecode(compactor.compactObject(row)) as Map<String, Object?>;
    return XtreamReloadChannel(
      channelId: _text(row['stream_id']),
      name: _text(row['name']),
      extraMetadata: Map.unmodifiable(extra),
    );
  }

  String _text(Object? value) => value?.toString() ?? '';
}
